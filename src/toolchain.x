/*  toolchain.x -- Host preprocessing, compilation, archive, and link actions

    Copyright (c) 2026 Gary William Flake.

    Resolves host tools and builds typed argv. Every action runs as a
    `lib/process.x` command, without a shell.
*/

#pragma once
#include "cli/cli.x"
#include "path.x"
#include "process.x"

/** Holds resolved host tools, native layout, and borrowed option `List`s.
    The record returned by `Toolchain.new` is `Scope`-owned. Its `String`s
    follow their owning canonical pools, which may be ancestors; `cpp_args`,
    `cc_args`, and `ld_args` are retained without copying.
*/
typedef struct Toolchain {
  String cc, ar, include_dir, runtime_lib, List cpp_args, cc_args, ld_args;
  int verbose, dry_run, keep_system_includes, inline_macro_expansions;
} *Toolchain;

/** Describes one `Scope`-owned host-tool argv action and its reporting policy.
    The `arguments` `List` is retained without copying, follows its owning
    canonical pool, and must remain valid through the action's execution.
*/
typedef struct ToolAction {
  Symbol phase, List arguments, int verbose, dry_run, inherit_stdio, report;
} *ToolAction;

/** Tracks one `Scope`-owned started action and its job.
    A tool that could not start has no job and keeps the error its
    `ToolRun.wait` reports. The borrowed action must remain valid through
    that wait.
*/
typedef struct ToolRun {
  ToolAction action, Job job, String start_error;
} *ToolRun;

#include <ctype.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "report.x"
#include "utils.x"

// command reports

static macro Stmt $report.toolchain_tool_failed(Expr $phase, Expr $status) =>
  Diagnostics.driver_report(
    %"$($phase.str()) failed with status $($status)", NULL);

static macro Stmt $report.toolchain_tool_missing(Expr $error, Expr $phase) =>
  Diagnostics.driver_report($error, _tool_selection($phase));

// tool selection

/** Creates a `Scope`-owned host toolchain with the tools, native options,
    and verbose and dry-run modes of `request`, and resolves its native
    layout. Tool selection is explicit value, `X2C_CC` or `X2C_AR`,
    `CC` or `AR`, the installed toolchain record, then `cc` or `ar`.
    Explicit tool `String`s and option `List`s are borrowed without copying
    their contents.

    Raises: `<alloc-fail>` or `<size-limit>` while constructing the toolchain
    or its canonical layout.
*/
Toolchain Toolchain.new(CliRequest request) {
  Toolchain t = _toolchain(request.cc, request.ar);
  t.cpp_args = request.cpp_args; t.cc_args = request.cc_args;
  t.ld_args = request.ld_args;
  t.verbose = request.verbose; t.dry_run = request.dry_run;
  return t;
}

/** Creates the toolchain that builds meta code with `cc`. It selects the
    archiver as `Toolchain.new` does and has no native options.
*/
Toolchain Toolchain.for_meta(String cc) => _toolchain(cc, NULL);

/** Returns the host C compiler that builds meta code, which runs in this
    process's host: `explicit`, `X2C_META_CC`, `META_CC`, or `cc`, never
    the target compiler.
*/
String Toolchain.meta_cc(String explicit) => _tool(explicit, "META_CC", "cc");

// actions

/** Inherits the standard streams and suppresses the failure summary. */
void ToolAction.as_program(ToolAction action) {
  action.inherit_stdio = 1;
  action.report = 0;
}

/** Builds but does not start one C compilation action.
    Generated include directories precede the x2c include directory and
    configured compiler arguments. The action requests dependency output at
    `depfile` with `object` as its target.

    Raises: `<alloc-fail>` or `<size-limit>` while constructing the action.
*/
ToolAction Toolchain.compile_action(
  Toolchain t, String source, String object, String depfile, List gen_dirs) =>
  _action(
    t, <compile>, @(_compile_arguments(t, gen_dirs)),
    "-MMD", "-MP", "-MF", depfile, "-MT", object, "-c", source, "-o", object);

/** Builds the preprocessor action whose output identifies an object.
    It uses the compilation's native flags and include order and keeps line
    markers, so source locations belong to the identity.

    Raises: `<alloc-fail>` or `<size-limit>` while constructing the action.
*/
ToolAction Toolchain.preprocess_action(
  Toolchain t, String source, String output, List gen_dirs) =>
  _action(
    t, <preprocess>, @(_compile_arguments(t, gen_dirs)), "-E", source,
    "-o", output);

/** Builds but does not start an `ar rcs` action in object-list order.
    The action does not remove an existing archive, so callers requiring exact
    membership must unlink `output` before it runs.

    Raises: `<alloc-fail>` or `<size-limit>` while constructing the action.
*/
ToolAction Toolchain.archive_action(
  Toolchain t, String output, List objects) =>
  _action(t, <archive>, t.ar, "rcs", output, @objects);

/** Builds but does not start a host-compiler link action.
    Input order is preserved; configured linker arguments, the matching x2c
    runtime archive, and `-lm` follow the inputs.

    Raises: `<alloc-fail>` or `<size-limit>` while constructing the action.
*/
ToolAction Toolchain.link_action(Toolchain t, String output, List inputs) =>
  _action(
    t, <link>, t.cc, @inputs, @(t.ld_args), t.runtime_lib, "-lm", "-o", output);

/** Links a NativeModule host with one exported copy of the whole runtime. */
ToolAction Toolchain.runtime_host_action(
  Toolchain t, String output, List inputs) {
#ifdef __APPLE__
  List runtime = $(%"-Wl,-force_load,$(t.runtime_lib)", "-Wl,-export_dynamic");
#else
  List runtime = $("-rdynamic", "-Wl,--whole-archive", t.runtime_lib,
                   "-Wl,--no-whole-archive", "-ldl");
#endif
  return _action(
    t, <link>, t.cc, @inputs, @(t.ld_args), @runtime, "-lm", "-o", output);
}

/** Links a loadable image that carries one exported copy of the whole
    runtime, for a host process that is not an x2c program. `name` is the
    published file; its basename becomes the name modules linked against
    the image record, so a process that already loaded the image resolves
    them to it. Symbols the image leaves undefined, such as the host's own
    interface, bind when the host loads it.
*/
ToolAction Toolchain.runtime_image_action(
  Toolchain t, String output, List inputs, String name) {
  String published = Path.basename(name), runtime = t.image_runtime();
#ifdef __APPLE__
  List image = $(
    "-dynamiclib", "-undefined", "dynamic_lookup",
    "-install_name", %"@rpath/$published", %"-Wl,-force_load,$runtime");
#else
  List image = $(
    "-shared", "-Wl,-Bsymbolic-functions", %"-Wl,-soname,$published",
    "-Wl,--whole-archive", runtime, "-Wl,--no-whole-archive", "-ldl");
#endif
  return _action(
    t, <link>, t.cc, @inputs, @(t.ld_args), @image, "-lm", "-o", output);
}

/** Returns the runtime archive a runtime image links. A shared object
    needs position-independent code, which macOS always compiles; other
    hosts keep it in `libx2c-pic.a` beside the ordinary archive.
*/
String Toolchain.image_runtime(Toolchain t) {
#ifdef __APPLE__
  return t.runtime_lib;
#else
  return %"$(t.runtime_lib.remove_suffix(".a"))-pic.a";
#endif
}

/** Builds but does not start the link of a native module. The module leaves
    the x2c runtime unresolved and uses the loading process's copy. macOS
    links a bundle against `loader`, so a runtime function that executable
    lacks fails this link. Without a loader, macOS binds the runtime when
    the image loads, as other hosts do. Other hosts link a shared object whose
    calls to its own functions never bind to a same-named compiler function;
    a missing runtime function fails when the host loads it.

    Raises: `<alloc-fail>` or `<size-limit>` while constructing the action.
*/
ToolAction Toolchain.module_action(
  Toolchain t, String output, List inputs, String loader) =>
  _action(
    t, <link>, t.cc, @inputs, @(t.ld_args), @(_module_shape(loader)),
    "-o", output);

/** Creates a `Scope`-owned action that reports nonzero status by default.
    The action retains `arguments` without copying them.

    Raises: `<alloc-fail>` when the action cannot be allocated.
*/
ToolAction ToolAction.new(
  Symbol phase, List arguments, int verbose, int dry_run) {
  ToolAction action = xcalloc(1, sizeof(struct ToolAction));
  *action = (struct ToolAction) {
    .phase = phase, .arguments = arguments, .verbose = verbose,
    .dry_run = dry_run, .report = 1};
  return action;
}

// running tools

/** Starts and waits for the action, returning its final status.

    Raises: the same construction and capture-reading causes as
    `ToolAction.start` and `ToolRun.wait`.
*/
int ToolAction.run(ToolAction action) => action.start().wait();

/** Starts the action without a shell and returns a `Scope`-owned execution.
    Verbose and dry-run actions print their quoted argv to stderr. A dry run
    starts no child.

    Raises: `<alloc-fail>` or `<size-limit>` while constructing the execution
    or argv.
*/
ToolRun ToolAction.start(ToolAction action) {
  if (action.verbose || action.dry_run) {
    report_suspend();
    _print_action(action.phase, action.arguments);
  }
  ToolRun execution = xcalloc(1, sizeof(struct ToolRun));
  execution.action = action;
  if (action.dry_run) return execution;
  Job command = action.inherit_stdio ?
    action.arguments.job().live() : _captured(action.arguments);
  execution.job = _start_tool(
    command, action.arguments.car(), execution.start_error);
  return execution;
}

/** Checks whether an execution can be waited without blocking. A dry run
    and a tool that could not start are ready immediately.
*/
int ToolRun.ready(ToolRun t) => !t.job || t.job.ready();

/** Waits for an execution, forwards its captured streams, and returns its
    shell-style status. Signals return `128 + signal`, and a dry run
    returns 0. A tool that could not start reports why, with how to select
    another, and returns 127. Captured output goes to stderr; program
    actions inherit standard streams.

    Raises: `<io-fail>`, `<bad-arg>`, `<size-limit>`, or `<alloc-fail>` while
    reading either capture as a `String`.
*/
int ToolRun.wait(ToolRun execution) {
  ToolAction action = execution.action;
  if (action.dry_run) return 0;
  Job job = execution.job;
  if (!job) {
    $report.toolchain_tool_missing(execution.start_error, action.phase);
    return 127;
  }
  int status = job.status();
  report_suspend();
  if (job.output_text) fputs(job.output_text, stderr);
  if (job.errors_text) fputs(job.errors_text, stderr);
  if (status && action.report)
    $report.toolchain_tool_failed(action.phase, status);
  return status;
}

// host preprocessing

/** Runs the configured C preprocessor without a shell.
    `include_dirs` precede the system directories, and the runtime header
    directory follows them, so a generated `string.h` never replaces the C
    library's. System headers keep their include directives when the host
    supports that mode. `output`, `errors`, and `dependencies` are cleared
    before use. Source and include paths remain distinct argv elements, and
    stdout and stderr are captured separately. The temporary depfile is read
    into `dependencies` when present, then its directory is removed. A raised
    `<io-fail>`, `<bad-arg>`, `<size-limit>`, or `<alloc-fail>` can transfer
    before removal. Returns the shell-style child status, 127 when the
    preprocessor cannot start, or -1 when `fname` is NULL. Temporary-directory
    creation and removal failures raise. This operation does not consult
    `dry_run`.

    Raises: `<io-fail>`, `<bad-arg>`, `<size-limit>`, or `<alloc-fail>` while
    reading text, constructing arguments, or managing the temporary directory.
*/
int Toolchain.preprocess(
  Toolchain t, const char *fname, List include_dirs, const char *imacros,
  String &output, String &errors, String &dependencies) {
  output = NULL; errors = NULL; dependencies = NULL;
  if (!fname) return -1;
  if (!t.keep_system_includes)
    t.keep_system_includes = _accepts(t.cc, "-fkeep-system-includes");
  if (!t.inline_macro_expansions)
    t.inline_macro_expansions = _accepts(t.cc, "-ftrack-macro-expansion=0");
  Path scratch = Path.temp_dir();
  String depfile = %"$scratch/cpp.d";
  List arguments = _cpp_arguments(t, include_dirs, imacros, depfile, fname);
  if (t.verbose) _print_action(<preprocess>, arguments);
  /* The empty standard input is the main file, so the unit is an included
     file whose own `#pragma once` stops an include cycle from splicing it
     again. The host ignores that pragma in a main file. */
  Job command = _captured(arguments).options(input: "");
  int status = _capture(command, arguments.car(), output, errors);
  /* The dependency file is consumed and removed even after host failure. The
     returned status tells the caller whether stdout is usable. */
  try dependencies = Path.read_text(depfile);
  catch %(not-found *): {}
  scratch.remove_tree();
  return status;
}

// default search paths

/** Returns the directories the C compiler searches for headers and libraries
    without explicit options, as it reports them, plus the `lib` directory
    beside each reported `include` directory. A compiler that reports none
    contributes none.
*/
List Toolchain.search_directories(Toolchain t) {
  Array directories = [];
  List flags = t.cc_args;
  String output = NULL, errors = NULL;
  List search = %($(t.cc) @flags "-E" "-v" "-x" "c" "/dev/null");
  if (!tool_capture(search, output, errors))
    _add_include_directories(directories, errors);
  List arguments = %($(t.cc) @flags "-print-search-dirs");
  if (!tool_capture(arguments, output, errors))
    _add_library_directories(directories, output);
  return directories.list_free();
}

// capturing tool output

/** Runs the host tool `arguments` without a shell, captures both streams,
    and returns its shell-style status. A tool that cannot start returns 127
    and leaves the reason in `errors`.
*/
int tool_capture(List arguments, String &output, String &errors) =>
  _capture(_captured(arguments), arguments.car(), output, errors);

// tool configuration

static Toolchain _toolchain(String cc, String ar) {
  Toolchain t = xcalloc(1, sizeof(struct Toolchain));
  t.cc = _tool(cc, "CC", "cc");
  t.ar = _tool(ar, "AR", "ar");
  _layout(t);
  return t;
}

/* How the user selects the tool that runs `phase`, or NULL. */
static String _tool_selection(Symbol phase) {
  switch (phase) {
    case <archive>: return "select an archiver with --ar, X2C_AR, or AR";
    case <compile>: case <preprocess>: case <link>:
      return "select a C compiler with --cc, X2C_CC, or CC";
  }
  return NULL;
}

/* The explicit tool, `X2C_<NAME>`, `<NAME>`, the installed toolchain
   record's `<NAME>=` line, then `fallback`. */
static String _tool(String explicit, String name, String fallback) {
  if (explicit) return explicit;
  String value = Env.get(%"X2C_$name");
  if (!value) value = Env.get(name);
  if (!value) value = _recorded_tool(name);
  return value ? value : fallback;
}

static String _recorded_tool(String name) {
  String home = Compiler.home_dir(), record = NULL;
  if (!home) return NULL;
  try record = Path.read_text(%"$home/lib/x2c/toolchain");
  catch %(not-found *): {}
  foreach (String line in record.split_lines())
    if (line.startswith(%"$name=")) return line.remove_prefix(%"$name=");
  return NULL;
}

/* A staged compiler links its stage-local runtime, and the bootstrap
   compiler the checked-in bootstrap's. A compiler with a home uses
   `<home>/lib/libx2c.a`, or in a checkout the stage 0 archive built with
   the headers `<home>/include/x2c` names. Without a home, the layout is
   read from the executable's own prefix. No compiler links an unrelated
   runtime.
*/
static void _layout(Toolchain t) {
  String home = Compiler.home_dir(), stage = Compiler.stage_dir();
  String bootstrap = Compiler.bootstrap_runtime_dir();
  String executable = Compiler.driver_executable(), prefix = home;
  if (!prefix)
    prefix = Path.dirname(executable ? Path.dirname(executable) : ".");
  t.include_dir = %"$prefix/include/x2c";
  t.runtime_lib = %"$prefix/lib/libx2c.a";
  if (stage) t.runtime_lib = %"$stage/libx2c.a";
  else if (bootstrap) t.runtime_lib = %"$bootstrap/libx2c.a";
  else if (home && !Path.is_file(t.runtime_lib))
    t.runtime_lib = %"$home/builds/0/libx2c.a";
}

// native actions

static ToolAction _action(Toolchain t, Symbol phase, List @arguments) =>
  ToolAction.new(phase, arguments, t.verbose, t.dry_run);

static List _compile_arguments(Toolchain t, List gen_dirs) => $(
  t.cc, "-fsigned-char",
  @(gen_dirs.map(%!(directory) => $("-iquote", directory)).flatten()),
  "-iquote", t.include_dir, @(t.cc_args));

static List _module_shape(String loader) {
#ifdef __APPLE__
  return loader ? %("-bundle" "-bundle_loader" $loader)
                : %("-bundle" "-undefined" "dynamic_lookup");
#else
  return %("-shared" "-Wl,-Bsymbolic-functions");
#endif
}

// tool execution

static Job _captured(List arguments) =>
  arguments.job().options(stdout: <capture>, stderr: <capture>);

/* A tool that cannot start has no job and leaves the error in `failure`.
   Callers give it the status 127 a shell gives a missing program. */
static Job _start_tool(Job command, String program, String &failure) {
  Job job = NULL;
  try job = command.start();
  catch %((!or not-found io-fail) *detail): {
    long error = detail.assoc(<"errno">);
    failure = %"cannot run '$program': $(String.new(strerror((int) error)))";
  }
  return job;
}

// quoted argv

static void _print_action(Symbol phase, List arguments) {
  fprintf(stderr, "x2c: %s", phase.str());
  foreach (String argument in arguments) {
    fputc(' ', stderr);
    _print_argument(argument);
  }
  fputc('\n', stderr);
}

static void _print_argument(String argument) {
  if (_shell_safe(argument)) {
    fputs(argument, stderr);
    return;
  }
  fputc('\'', stderr);
  foreach (char ch in argument) {
    if (ch == '\'') fputs("'\\''", stderr);
    else fputc(ch, stderr);
  }
  fputc('\'', stderr);
}

static int _shell_safe(String argument) {
  if (!argument || !argument[0]) return 0;
  foreach (char raw in argument) {
    unsigned char ch = raw;
    if (!(isalnum(ch) || strchr("_+-=.,/:@", ch))) return 0;
  }
  return 1;
}

// preprocessor invocation

/* 1 when the host preprocessor accepts the GCC `option`, and -1
   otherwise. `-fkeep-system-includes` keeps system include directives;
   `-ftrack-macro-expansion=0` keeps a system macro's expansion on its
   source line, so line markers do not split a symbol such as `<stdout>`. */
static int _accepts(String cc, String option) {
  String output = NULL, errors = NULL;
  List probe = %($cc "-E" "-x" "c" $option "/dev/null");
  return tool_capture(probe, output, errors) == 0 ? 1 : -1;
}

static int _capture(
  Job command, String program, String &output, String &errors) {
  Job job = _start_tool(command, program, errors);
  if (!job) {
    errors = %"x2c: error: $errors\n";
    return 127;
  }
  int status = job.status();
  output = job.output_text;
  errors = job.errors_text;
  return status;
}

static List _cpp_arguments(
  Toolchain t, List include_dirs, String macros, String depfile,
  String source) => %(
    $(t.cc) "-E" "-x" "c"
    "-D__asm(x)=" "-D__asm__(x)=" "-D__attribute__(x)="
    "-D__format__(x)=" "-D__printf__(x)=" "-D__inline__="
    "-D__inline=" "-D_Nullable=" "-D_Nonnull=" "-DX2CCPP"
    "-D__restrict=" "-D__extension__=" "-Wno-unicode"
    "-Wno-invalid-pp-token"
    @(t.keep_system_includes > 0 ? %("-fkeep-system-includes") : NULL)
    @(t.inline_macro_expansions > 0 ? %("-ftrack-macro-expansion=0") : NULL)
    "-I" "." @(_includes("-I", Compiler.cpp_include_dirs()))
    @(_includes("-I", include_dirs))
    @(_includes("-idirafter", Compiler.default_include_dirs()))
    @(t.cpp_args) @(macros ? %("-imacros" $macros) : NULL)
    "-MMD" "-MF" $depfile "-MT" "x2c-dependencies"
    "-include" $source "-");

static List _includes(String option, List directories) =>
  directories.map(%!(directory) => $(option, directory)).flatten();

// search path assembly

/* `-v` lists the header search after each `search starts here` line and
   stops at `End of search list`. */
static void _add_include_directories(Array directories, String listing) {
  int listed = 0;
  foreach (String line in listing.split_lines()) {
    if (line.startswith("End of search list")) return;
    if ("search starts here" in line) listed = 1;
    else if (listed) _add_include_directory(directories, line);
  }
}

/* A listed directory may carry a note such as ` (framework directory)`. */
static void _add_include_directory(Array directories, String line) {
  String directory = line.strip(" ");
  int note = directory.find(" (");
  if (note >= 0) directory = directory[:note];
  directories.push(directory);
  if (directory.endswith("/include"))
    directories.push(Path.dirname(directory).join("lib"));
}

static void _add_library_directories(Array directories, String output) {
  foreach (String line in output.split_lines()) {
    if (!line.startswith("libraries: ")) continue;
    String list = line.remove_prefix("libraries: ").remove_prefix("=");
    foreach (String directory in list.split(":"))
      if (directory) directories.push(directory);
  }
}
