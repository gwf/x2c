/*  build.x -- the native build of one target

    Copyright (c) 2026 Gary William Flake.

    Direct operands and project targets reach a build as the same
    `CliRequest`. This module places the target's native artifacts and lowers
    them to toolchain actions; translation uses the shared compiler service.
*/

#pragma once
#include "project/project.x"
#include "deps.x"
#include "toolchain.x"
#include "frontend.x"

/** Holds `Scope`-owned mutable state for one prepared native build target.
    `CliRequest.prepare` allocates the record in the current `Scope` and
    borrows the supplied request pointer without copying it; that request
    must outlive the `Build` and may belong outside the per-target
    `Context`. `Toolchain` and `Array` storage allocated during preparation
    follow the current `Scope`, while referenced `String`s and `List`s keep
    their canonical pool lifetimes. `cleanup` manages only a temporary
    filesystem tree.
*/
typedef struct Build {
  CliRequest request, Toolchain toolchain;
  String work_dir, gen_root, obj_root, dep_root, state_root, output;
  int temporary, Array c_sources, gen_dirs, native_inputs, objects, units;
  Array packages;
  String compile_directory, Array compile_commands;
  unsigned long started_at;
  double started_wall;
  unsigned long xlat_start, cc_start, final_at;
  unsigned long long gen_bytes;
  int xlat_n, xlat_done, xlat_cached, cc_n, cc_done, cc_cached, final_cached;
} *Build;

#include <errno.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "json.x"
#include "report.x"

/* build command reports. */

static macro Stmt $fail.build_input_unsupported(Expr $input) =>
  Diagnostics.driver_error(
    %"unsupported build input: $($input); program arguments follow '--'");

static macro Stmt $fail.build_archive_nested(Expr $input) =>
  Diagnostics.driver_error(
    %"cannot nest an archive in a static library: $($input)");

static macro Stmt $fail.build_extension_empty(Expr $package) =>
  Diagnostics.driver_error(
    %"extension directory '$($package)' has no src/*.x files");

static macro Stmt $fail.build_runtime_missing(Expr $runtime) =>
  Diagnostics.driver_error(%"matching x2c runtime is unavailable: $($runtime)");

static macro Stmt $progress.build_database_written(Expr $path) =>
  report_line(<muted>, %"  Compilation database $($path)");

static macro Stmt $progress.build_compiler_used(Expr $b, Expr $jobs) =>
  report_line(<muted>, %"  Compiled with $($b.toolchain.cc) using $($jobs)");

static macro Stmt $progress.build_intermediates(Expr $b) =>
  report_line(<muted>, %"  Intermediates $($b.work_dir) ($(_retention($b)))");

static macro Stmt $progress.build_output_size(Expr $b, Expr $size) =>
  report_line(<muted>, %"  Output $($b.output) ($($size))");

static macro Stmt $progress.build_debug_symbols(Expr $b) =>
  report_line(<muted>, %"  Debug symbols $($b.output).dSYM");

static macro Stmt $progress.build_running(Expr $b) =>
  fprintf(stderr, "Running %s\n", $b.output);

static macro Stmt $progress.build_translation_cached(Expr $input) =>
  fprintf(stderr, "x2c: up-to-date translate %s\n", $input);

static macro Stmt $report.build_database_unwritable(Expr $path) =>
  Diagnostics.driver_report(
    %"cannot write compilation database: $($path)", NULL);

static macro Stmt $progress.build_compilation_cached(Expr $source) =>
  fprintf(stderr, "x2c: up-to-date compile %s\n", $source);

static macro Stmt $progress.build_final_cached(Expr $phase, Expr $output) =>
  fprintf(stderr, "x2c: up-to-date %s %s\n", $phase, $output);

static macro Stmt $progress.build_link_unchanged(Expr $output) =>
  fprintf(stderr, "x2c: unchanged link %s\n", $output);

static macro Stmt $report.build_replace_failed(Expr $output, Expr $reason) =>
  Diagnostics.driver_report(
    %"cannot replace $($output): $(String.new($reason))", NULL);

static macro Stmt $report.build_output_unwritable(
  Expr $output, Expr $reason) =>
  Diagnostics.driver_report(
    %"cannot write $($output): $(String.new($reason))", NULL);

static macro Stmt $warn.build_cleanup_failed(Expr $directory) =>
  fprintf(
    stderr, "x2c: warning: cannot remove temporary build directory: %s\n",
    $directory);

static macro Stmt $fail.build_output_ambiguous() =>
  Diagnostics.driver_error(
    "--output is ambiguous with multiple compile-only inputs");

// source templates

static macro Expression $source.build.module(Expr $stamp) =>
  %"const char x2c_module_stamp[] = \"$($stamp)\";
Map x2c_module_targets(void) => \$module.targets();
";

static macro Expression $source.build.extension(Expr $name) =>
  %"void x2c_register_extension(const char *, Map (*)(void));
static Map _targets(void) => \$module.targets();
__attribute__((constructor)) static void _register(void) {
  x2c_register_extension(\"$($name)\", _targets);
}
";

static macro Expression $source.build.include(Expr $includes, Expr $source) =>
  %"$($includes)#include \"x2c-root$($source)\"\n";

static macro Expression $source.build.entry(
  Expr $includes, Expr $table, Expr $exports) =>
  %"#include \"compiler-meta.x\"
$($includes)macro Expression \$module.targets() =>
  $($table);
$($exports)";

// artifact paths

/* Artifact directories and object, dependency, and state paths all use this
   spelling-derived key. The input path is not canonicalized, so its spelling
   is part of incremental cache identity. */
static String _key(String path) {
  // The stem is interpolated, never a format: a path may contain a percent.
  String stem = Path.stem(path), digest = "%08x".printf(path.hash());
  return %"$stem-$digest";
}

static String _unit_dir(Build b, String unit) =>
  %"$(b.gen_root)/$(_key(unit))";

/* Where the build of a library target in `build_dir` put `unit`'s files. */
static String _library_unit_dir(String build_dir, String unit) =>
  %"$build_dir/gen/$(_key(unit))";

/* A unit's generated C, header, interface, and depfile share its stem. */
static String _unit_file(String directory, String unit, String suffix) =>
  %"$directory/$(Path.stem(unit))$suffix";

/* The state record of one artifact, keyed like the artifact. */
static String _state_path(Build b, String kind, String path) =>
  %"$(b.state_root)/$kind-$(_key(path))";

/* The suffix of one process's private sibling of a shared intermediate. */
static String _process_suffix(void) => "tmp.%ld".printf((long) getpid());

// preparing a build

/** Validates a native build request and returns its `Scope`-owned build state.
    It writes the default state seed and selected compiler and archiver back
    to `request`, chooses output and intermediate paths, and creates artifact
    directories unless this is a dry run. Invalid inputs or setup print a
    diagnostic and exit with status 2.
*/
Build CliRequest.prepare(CliRequest request) {
  _add_extensions(request);
  if (!request.inputs)
    Diagnostics.driver_error(
      "build requires input operands or a project manifest");
  Build b = xcalloc(1, sizeof(struct Build));
  *b = (struct Build) {
    .request = request, .c_sources = [], .gen_dirs = [], .units = [],
    .native_inputs = [], .objects = [], .packages = []};
  _add_inputs(b);
  if (request.compile_only) _check_compile_only(b);
  if (!request.state_seed) request.state_seed = "direct";
  _select_tools(b);
  if (request.compile_commands && !request.dry_run) b.compile_commands = [];
  b.output = _default_output(request);
  b.started_at = report_now_us();
  b.started_wall = _wall_seconds();
  _make_work_dirs(b);
  _check_runtime(b);
  return b;
}

/* A linked package's sources are units, translated in package mode. */
static void _add_extensions(CliRequest request) {
  foreach (String package, request.extensions) {
    String root = Path.absolute(package), parent = Path.dirname(root);
    List sources = Path.glob(%"$root/src/*.x");
    if (!sources) $fail.build_extension_empty(package);
    request.package_dirs = request.package_dirs.append($(parent));
    request.inputs = request.inputs.append(sources)
      .append(Path.glob(%"$root/src/*.c"));
  }
}

/* x2c sources translate, C sources compile, and objects and archives link
   as given. */
static void _add_inputs(Build b) {
  CliRequest request = b.request;
  foreach (String input, request.inputs) {
    // A dry run runs nothing and reads nothing, and a planned target's
    // archive exists only after the build it is printing would run.
    if (!request.dry_run) CliRequest.require_input(input);
    if (Path.is_x2c_source(input)) b.xlat_n++;
    else if (input.endswith(".c")) b.c_sources.push(input);
    else if (input.endswith(".o", ".a"))
      b.native_inputs.push(input);
    else $fail.build_input_unsupported(input);
    if (request.kind == <static-lib> && input.endswith(".a"))
      $fail.build_archive_nested(input);
  }
}

/* Compile-only builds make one object per source. Without a named build
   directory, their public object names must be distinct. */
static void _check_compile_only(Build b) {
  List inputs = b.request.inputs;
  if (b.native_inputs)
    Diagnostics.driver_error("compile-only accepts only .x and .c inputs");
  if (inputs.cdr() && b.request.output)
    $fail.build_output_ambiguous();
  if (b.request.build_dir) return;
  Map destinations = {};
  foreach (String input, inputs) {
    String object = _object_name(input);
    if (object in destinations) {
      String first = destinations[object];
      Diagnostics.driver_error(
        %"object '$object' has inputs '$first' and '$input'; use --build-dir");
    }
    destinations[object] = input;
  }
}

static String _object_name(String input) => %"$(Path.stem(input)).o";

/* The selected compiler and archiver go back to the request. */
static void _select_tools(Build b) {
  CliRequest request = b.request;
  b.toolchain = Toolchain.new(request);
  request.cc = b.toolchain.cc; request.ar = b.toolchain.ar;
  // A module's code is placed wherever the loader maps it.
  if (request.kind == <module> || request.kind == <run-module>)
    b.toolchain.cc_args = %("-fPIC" @(b.toolchain.cc_args));
}

/* An unnamed output is named for the first input and the kind.
   `Build.finish` places a run's output in the work directory. */
static String _default_output(CliRequest request) {
  if (request.output) return request.output;
  if (request.command == <run>) return NULL;
  String stem = Path.stem(request.inputs.car());
  if (request.compile_only && !request.inputs.cdr())
    return _object_name(request.inputs.car());
  if (request.kind == <executable>) return "a.out";
  return TargetKind.product(request.kind, stem);
}

/* Intermediates go to the requested directory, which the build keeps, or to
   a temporary one that a successful build removes. */
static void _make_work_dirs(Build b) {
  CliRequest request = b.request;
  b.work_dir = _kept_dir(request);
  b.temporary = !b.work_dir;
  try {
    if (!b.work_dir && request.dry_run) b.work_dir = "/tmp/x2c-build-dry-run";
    if (!b.work_dir) b.work_dir = Path.temp_dir();
    b.gen_root = %"$(b.work_dir)/gen";
    b.obj_root = %"$(b.work_dir)/obj";
    b.dep_root = %"$(b.work_dir)/dep";
    if (!b.temporary) b.state_root = %"$(b.work_dir)/.x2c-state";
    List roots = $(b.gen_root, b.obj_root, b.dep_root, b.state_root);
    if (!request.dry_run)
      foreach (Path root, roots) if (root) root.make_dirs();
  }
  catch %(io-fail *detail): Diagnostics.host_error(detail);
}

static String _kept_dir(CliRequest request) {
  if (request.build_dir) return request.build_dir;
  return request.save_temps ? ".x2c-build" : NULL;
}

/* An executable links the runtime archive that matches this compiler. */
static void _check_runtime(Build b) {
  int image = b.request.kind == <run-module> && b.request.export_runtime;
  if (b.request.compile_only || (b.request.kind != <executable> && !image))
    return;
  String runtime = image ? b.toolchain.image_runtime()
                         : b.toolchain.runtime_lib;
  if (access(runtime, R_OK))
    $fail.build_runtime_missing(runtime);
}

// translated units

/** Returns the generated-file directory for `input`.
    The directory is derived from the input path and created unless this is
    a dry run. Native registration belongs to `Build.add_generated`.
*/
String Build.generated_dir(Build b, String input) {
  String directory = _unit_dir(b, input);
  if (!b.request.dry_run) Path.make_dirs(directory);
  return directory;
}

/** Reports whether translated C and header artifacts match current inputs.
    Returns zero without retained state, during a dry run, when either output
    is absent, or when any compiler, tool, option, depfile, or dependency
    fingerprint cannot be read or differs.
*/
int Build.translation_current(Build b, String input, String directory) {
  if (!b.state_root || b.request.dry_run) return 0;
  foreach (String suffix, %(".c" ".h" ".xi"))
    if (!Path.is_file(_unit_file(directory, input, suffix))) return 0;
  int ok = 1;
  uint64_t hash = _translation_fingerprint(b, input, directory, ok);
  int current = ok && _state_matches(_state_path(b, "x", input), hash);
  if (current && b.request.verbose)
    $progress.build_translation_cached(input);
  return current;
}

static uint64_t _translation_fingerprint(
  Build b, String input, String directory, int &ok) {
  CliRequest request = b.request;
  uint64_t hash = _state_base(request, b.toolchain.cc, ok);
  hash = _state_text(hash, "translate");
  hash = _state_text(hash, input);
  hash = _translation_options(hash, request, ok);
  return _state_dependencies(hash, _unit_file(directory, input, ".d"), ok);
}

static uint64_t _translation_options(
  uint64_t hash, CliRequest request, int &ok) {
  hash = _state_list(hash, request.include_dirs);
  hash = _state_list(hash, request.package_roots());
  hash = _state_list(hash, request.cpp_args);
  // The project meta build compiles with these and its own C compiler.
  hash = _state_list(hash, request.cc_args);
  hash = _state_tool(hash, Toolchain.meta_cc(request.meta_cc), ok);
  hash = _state_text(hash, request.no_cpp ? "no-cpp" : "cpp");
  hash = _state_text(
    hash, request.cpp_expansion && !request.no_cpp ? "expand" : "unexpanded");
  hash = _state_text(hash, request.live_symbols ? "live" : "prelude");
  hash = _state_text(hash, request.cpp_symbols ? "cpp-symbols" : "raw");
  hash = _state_text(
    hash, request.source_map ? "source-map" : "generated-lines");
  hash = _state_text(
    hash, request.strict_regions ? "strict-regions" : "normal-regions");
  // The translation's preprocessor run consults these as the C compiler does.
  foreach (String name, %("CPATH" "C_INCLUDE_PATH" "SDKROOT"))
    hash = _state_text(hash, Env.get(name));
  // A loaded module's functions can compute what the translation emits.
  foreach (String module, request.native_modules)
    hash = _state_file(hash, module, ok);
  return hash;
}

/** Starts translation reporting for `input` and initializes timing when unset.
*/
void Build.begin_translation(Build b, String input) {
  if (!b.xlat_start) b.xlat_start = report_now_us();
  report_progress(<translate>, b.xlat_done, b.xlat_n, input);
}

/** Records one completed translation and reports the phase when all finish.
    A nonzero `cached` value also increments the cached-translation count.
*/
void Build.end_translation(Build b, String input, int cached) {
  b.xlat_done++;
  if (cached) b.xlat_cached++;
  report_progress(<translate>, b.xlat_done, b.xlat_n, input);
  if (b.xlat_done != b.xlat_n) return;
  String noun = b.xlat_n == 1 ? "x2c file" : "x2c files";
  report_phase(
    <translate>, b.xlat_n, noun, b.xlat_cached,
    report_now_us() - b.xlat_start);
}

/** Records the successful translation fingerprint when retained state exists.
    Dry runs, incomplete fingerprints, and a source edited while the build ran
    are ignored, so the generated C is never reused for an input it does not
    match. Writing the private state file is best effort; after a write or
    rename failure, cleanup attempts to unlink the temporary file but cannot
    guarantee its removal.
*/
void Build.record_translation(Build b, String input, String directory) {
  if (!b.state_root || b.request.dry_run) return;
  String depfile = _unit_file(directory, input, ".d");
  int ok = 1;
  uint64_t hash = _translation_fingerprint(b, input, directory, ok);
  if (ok && _files_unchanged(b, _depfile_inputs(depfile)))
    _state_write(_state_path(b, "x", input), hash);
}

/** Registers generated artifacts for native compilation.
    Counts the C and header bytes, appends the C source, and adds include
    directories and native compile options for imported packages. Programs
    also add ordered package archives and link flags; an absent archive prints
    a diagnostic and exits with status 2. Static libraries skip link inputs.
*/
void Build.add_generated(Build b, String input, String directory) {
  String source = _unit_file(directory, input, ".c");
  b.gen_bytes += Path.regular_bytes(source);
  b.gen_bytes += Path.regular_bytes(_unit_file(directory, input, ".h"));
  b.c_sources.push(source);
  b.units.push(input);
  if (!(directory in b.gen_dirs)) b.gen_dirs.push(directory);
  long first = b.packages.len();
  _collect_packages(b.request, input, directory, b.packages);
  for (long i = first; i < b.packages.len(); i++)
    _package_headers(b, b.packages[i]);
}

/* The web builder translates before choosing which package sources to
   compile for Wasm. Report package identifiers without native link setup. */
void report_translated_packages(CliRequest request) {
  Array packages = [];
  foreach (String input, request.inputs)
    _collect_packages(request, input, request.build_dir, packages);
  foreach (Path package in packages) puts(package.basename());
}

/* Imported packages reach the build through the unit's recorded
   dependencies. Only an import pulls a package file into a consumer, and
   the record is present even when the translation result was reused. */
static void _collect_packages(
  CliRequest request, String input, String directory, Array packages) {
  List roots = request.package_roots();
  if (!roots) return;
  String self = Path.absolute(input);
  String depfile = _unit_file(directory, input, ".d");
  foreach (String dependency, _depfile_inputs(depfile)) {
    // A unit under a package directory that is not the package's own
    // source, such as a script kept beside it, consumes nothing by itself.
    if (dependency.startswith("search:") || dependency == self ||
        dependency == input)
      continue;
    String package = Compiler.package_directory(roots, dependency);
    if (!package || package in packages ||
        _package_built_here(request, roots, package))
      continue;
    packages.push(package);
  }
}

/* Whether one of the request's inputs is a source of `package`. A package's
   own sources, and a module built from them, link no archive of their own;
   a test or example inside the package directory imports the package like
   any consumer. */
static int _package_built_here(
  CliRequest request, List roots, String package) {
  /* A nonnull target package makes an absent lookup a mismatch. */
  foreach (String input, request.inputs)
    if (Compiler.package_directory(roots, input) == package &&
        Compiler.is_package_source(package, Path.absolute(input))) return 1;
  return 0;
}

/* Keep the include search order at the first unit that imports the package. */
static void _package_headers(Build b, String package) {
  b.gen_dirs.push(%"$package/builds");
  b.gen_dirs.push(%"$package/src");
}

/* A package's native compile options reach every consumer, and a program
   also links its archive and link inputs. */
static void _link_package(Build b, String package) {
  String builds = %"$package/builds";
  if (!(package in b.packages)) _package_headers(b, package);
  String name = package.split("/").last();
  // Older updaters could leave a compiled source archive in the new home.
  Path receipt = %"$package/SOURCE.json";
  if (receipt.is_file()) {
    // An unrelated source.json can alias the receipt on a case-folding disk.
    Var record = NULL;
    try record = Json.read_file(receipt);
    catch %(malformed *): {
      if ("SOURCE.json" in Path.list_dir(package))
        Diagnostics.driver_error(%"invalid source package receipt: $receipt");
    }
    if (record is <map> && record["package"] == name &&
        record["source"] is <string> &&
        record["x2c_version"] != Compiler.version())
      Diagnostics.driver_error(
        %"source package '$name' was built by another compiler; reinstall it");
  }
  String response = %"$builds/$name.native.rsp";
  CliRequest native = NULL;
  if (!access(response, F_OK)) {
    native = CliRequest.package_options(response, package);
    b.toolchain.cc_args = b.toolchain.cc_args.append(native.cc_args);
  }
  // Libraries take native compile options too; only programs link archives.
  if (b.request.kind == <static-lib>) return;
  String archive = %"$builds/lib$name.a";
  if (access(archive, R_OK))
    $fail.build_package_missing(name, archive);
  // The response file carries the link inputs the archive needs, so a
  // package built before it existed is the same unbuilt-package mistake
  // and is rebuilt; dropping them leaves undefined symbols at link.
  if (!native) $fail.build_package_missing(name, response);
  b.native_inputs.push(archive);
  b.toolchain.ld_args = b.toolchain.ld_args.append(native.ld_args);
}

// entry units

/** Records the compiler identity in an executable that exports the runtime. */
CliRequest Build.host_entry(Build b) {
  Path entry = %"$(b.work_dir)/module/x2c_host.x";
  entry.dirname().make_dirs();
  String identity = Compiler.identity(), driver = Compiler.driver_executable();
  entry.write_text(
    %"const char x2c_runtime_host_identity[] = $(identity.repr());\n" +
    %"const char x2c_runtime_host_compiler[] = $(driver.repr());\n");
  return _entry_request(b, $(entry));
}

/** Writes the entry unit of a native module and returns the request that
    translates it. The entry defines `x2c_module_targets`, which returns the
    targets of the native `meta` prototypes the module's x2c sources
    declare, and `x2c_module_stamp`, which holds the stamp the loading
    compiler must match.
*/
CliRequest Build.module_entry(Build b) {
  String stamp = Compiler.module_stamp();
  if (!stamp)
    Diagnostics.driver_error("cannot read the running compiler to stamp");
  Path entry = %"$(b.work_dir)/module/x2c_module.x";
  List rows = NULL;
  int runtime = b.request.kind == <run-module>, descriptors = 0;
  String wrappers = "";
  if (runtime) rows = _runtime_rows(b, descriptors, wrappers);
  String exports = wrappers + $source.build.module(stamp);
  if (descriptors)
    exports += "const char x2c_module_descriptors[] = "
               "\"x2c-module-descriptors:1\";\n";
  _write_entry(entry, b.units, exports, runtime, rows);
  return _entry_request(b, $(entry));
}

/** Writes the registration unit of each package the request links in with
    `--extension` and returns the request that translates them. A
    constructor registers the targets of the native `meta` prototypes the
    package's sources declare under the package's name, so any number of
    packages link into one compiler, which selects them without loading a
    module.
*/
CliRequest Build.extension_entries(Build b) {
  Array entries = [], Map packages = {};
  foreach (String package, b.request.extensions) {
    String root = Path.absolute(package), name = Path.basename(root);
    Path entry = %"$(b.work_dir)/extension/$name/x2c_extension_$name.x";
    _write_entry(
      entry, Path.glob(%"$root/src/*.x"),
      $source.build.extension(name), 0, NULL);
    entries.push(entry);
    packages[Path.absolute(entry)] = root;
  }
  CliRequest request = _entry_request(b, entries.list_free());
  request.collection_packages = packages;
  return request;
}

static CliRequest _entry_request(Build b, List entries) {
  CliRequest request = xmemdup(b.request, sizeof(struct CliRequest));
  request.inputs = entries;
  b.xlat_n += entries.len();
  return request;
}

/* Only a file initializer that calls a descriptor writer needs the
   pre-thread registration window. Ordinary function bodies may use
   already registered types, and static protocols register no descriptor. */
static int _registers_descriptor(ParsedUnit &unit) {
  Compiler c = unit.compiler;
  c.generate_protocol_adapters(unit.ast);
  Map referenced = {};
  foreach (Symbol area in %(<prepare> <protocol> <statics>))
    Ast.collect_binding_references(c.init_statements(area), referenced);
  foreach (List item in unit.ast)
    if (item ~= %(declare *)) Ast.collect_binding_references(item, referenced);
  foreach (String name in %("x2c_register_type" "Var_register_object_tag"
      "x2c_register_builtin_descriptor" "x2c_register_descriptor"
      "x2c_try_register_descriptor" "x2c_register_tagged_descriptor"
      "x2c_try_register_tagged_descriptor")) {
    List binding = c.sym.resolve_global($(name), NULL);
    if (binding && binding.cadr() in referenced) return 1;
  }
  return 0;
}

/* The target rows of a runtime module: one for each public function of
   its units. With `--function-report`, a function no `Func` can call gets
   no row, and the report lists every function as
   `(NAME SIGNATURE CROSSINGS)` or `(NAME SIGNATURE REASON)`. A function
   whose only obstacle is a `bool` or a pointer result with no Var tag is
   called through a wrapper, whose definition is added to `wrappers`. */
static List _runtime_rows(Build b, int &descriptors, String &wrappers) {
  Frontend frontend = Frontend.new(b.request);
  Array rows = [], listed = [], defined = [];
  String report = b.request.function_report;
  Map occupied = report ? _module_names(frontend, b.units) : NULL;
  foreach (String source in b.units) {
    struct ParsedUnit unit = {0};
    if (!frontend.open_reporting(source, unit))
      Diagnostics.driver_error(%"cannot read module functions in $source");
    defer unit.close();
    if (!descriptors) descriptors = _registers_descriptor(unit);
    Compiler c = unit.compiler;
    foreach (List item in unit.ast) {
      match (item) case %(function ?result (!set ?declarator
                                             (bind ?binding ?)) ?): {
        String name = Ast.binding_spelling(binding);
        if (!c.public_native_function(item, name)) continue;
        String refusal = NULL;
        if (report) {
          Type type =
            %(declare $result (bindings $declarator)).type_from_ast();
          List crossings = c.func_crossings(type, refusal);
          String wrapper_name = NULL;
          String wrapper = refusal
            ? _wrapper(
              c, occupied, name, type, wrapper_name, crossings, refusal)
            : NULL;
          if (wrapper) {
            defined.push(unit.context.export(wrapper));
            List row = $(wrapper_name, %(as $name));
            rows.push(unit.context.export(row));
          }
          Var crossing = refusal ? (Var) refusal : (Var) crossings;
          List line = %($name $(c.func_signature(type)) $crossing);
          listed.push(unit.context.export(line));
          if (wrapper) continue;
        }
        if (!refusal) rows.push(unit.context.export($(name)));
      }
    }
  }
  if (report) {
    String lines = "";
    foreach (List row in listed) lines += row.repr() + "\n";
    try Path.write_text(report, lines);
    catch %((!or not-found io-fail) *detail): Diagnostics.host_error(detail);
  }
  foreach (String definition in defined) wrappers += definition;
  defined.free();
  listed.free();
  return rows.list_free();
}

/* Reserves every file-scope source spelling before wrapper names are chosen.
   The generated entry includes these units, so a wrapper must not shadow
   even a private declaration in one of them. */
static Map _module_names(Frontend frontend, List units) {
  Map names = {};
  foreach (String source in units) {
    struct ParsedUnit unit = {0};
    if (!frontend.open_reporting(source, unit))
      Diagnostics.driver_error(%"cannot read module functions in $source");
    defer unit.close();
    foreach (List key in unit.compiler.sym.unit_symbols().keys())
      foreach (Var part in key)
        if (part is <string>) names[unit.context.export(part)] = 1;
  }
  return names;
}

static String _wrapper_name(Map occupied, String name) {
  String stem = %"x2c_wrap_$name", chosen = stem;
  for (int suffix = 1; chosen in occupied; suffix++)
    chosen = %"$(stem)_$suffix";
  occupied[chosen] = 1;
  return chosen;
}

/* Adapts bool to int and keeps the declared result when a Func can
   carry it. Only an otherwise unrepresented pointer needs void *.
   Returns the wrapper definition and its crossings, or NULL on refusal. */
static String _wrapper(
  Compiler c, Map occupied, String name, Type type, String &wrapper_name,
  List &crossings, String &refusal) {
  List params = NULL, Type result = NULL;
  type.function_parts(params, result);
  int changed = _is_bool(result);
  Type returned = changed ? %(int) : type.apply().declared();
  String declared = "", passed = "";
  Array taken = [];
  defer taken.free();
  int next = 0;
  foreach (Type parameter in params) {
    Type given = _is_bool(parameter) ? %(int) : parameter;
    changed |= !(given === parameter);
    String spelling = given.spelling();
    // A function pointer or array type is not spelled before its name.
    if (spelling.contains("(") || spelling.contains("[")) return NULL;
    String local = NULL;
    do local = %"a$(next++)"; while (local in occupied);
    String between = taken.len() ? ", " : "";
    declared += %"$between$spelling $local";
    passed += %"$between$local";
    taken.push(given);
  }
  List function = params ? $(<func>, taken.list()) : type.car();
  if (changed)
    crossings = c.func_crossings(cons(function, returned), refusal);
  if (!crossings) {
    Type resolved = c.sym.normalize_declared_type(returned);
    if (!resolved.canonicalize().is_pointer() ||
        resolved.discards_qualifiers(%(* void)))
      return NULL;
    returned = %(* void);
    crossings = c.func_crossings(cons(function, returned), refusal);
    if (!crossings) return NULL;
  }
  wrapper_name = _wrapper_name(occupied, name);
  String call = returned === %(void) ? "" : "return ";
  if (!params) declared = "void";
  String body = %"{ $call$name($passed); }";
  return %"static $(returned.spelling()) $wrapper_name($declared) $body\n";
}

static int _is_bool(Type type) {
  String spelling = type.spelling();
  return spelling == "bool" || spelling == "_Bool";
}

/* Writes the entry unit `entry`, which includes each of `units`, defines
   `$module.targets()`, a Map from the name of each native `meta` prototype
   they declare to a `Func` that calls it, and ends with `exports`. Units
   that declare no such prototype fail to translate. Each source is included
   by its absolute path through a link to the filesystem root beside the
   entry, so distinct sources with one name stay distinct and each unit's
   generated header is placed inside the entry's own generated directory.
   No include directory reaches the root. */
static void _write_entry(
  Path entry, List units, String exports, int runtime, List rows) {
  String includes = "", Array sources = [];
  foreach (String unit, units) {
    String source = Path.absolute(unit);
    includes = $source.build.include(includes, source);
    sources.push(source);
  }
  String declared = sources.list_free().repr();
  Path link = entry.dirname().join("x2c-root");
  try {
    entry.dirname().make_dirs();
    if (!Path.exists(link)) link.symlink_to("/");
    String table = runtime
      ? %"\$_x2c_target_map(%$(rows.repr()))"
      : %"\$_x2c_target_map(\$_x2c_declared_rows(%$declared))";
    entry.write_text($source.build.entry(includes, table, exports));
  }
  catch %(io-fail *detail): Diagnostics.host_error(detail);
}

// finishing a build

/** Compiles registered C sources and then archives or links the final output.
    Returns zero for success and one when compilation or the final native
    action fails. Compile-only requests stop after objects. Static archives
    reuse their recorded inputs. Native modules and executables always link
    because library selection and implicit linker inputs are not in the
    fingerprint. An identical relinked module keeps its old file so consumers
    stay current. The archiver or linker writes a private sibling that
    replaces the output by rename, so a concurrent build finds the whole
    previous artifact or the whole new one. Mapped macOS debug executables
    also produce a companion dSYM before cleanup; failed symbol assembly
    fails the build and preserves intermediates.
*/
int Build.finish(Build b) {
  List packages = b.request.link_packages(b.packages);
  foreach (String package in packages) _link_package(b, package);
  _place_unit_headers(b);
  _add_library_dirs(b);
  if (_compile_sources(b)) return 1;
  if (b.request.compile_only) return 0;
  int status = _finish_product(b);
  if (!status && !b.request.dry_run && b.request.kind == <static-lib>)
    _record_imports(b);
  if (b.request.kind != <static-lib>) b.packages = packages;
  return status;
}

/* The standard package archive publishes the imports of its compiled units.
   A current archive also repairs an absent or stale import record. */
static void _record_imports(Build b) {
  Path output = Path.absolute(b.output);
  Path root = Compiler.package_directory(b.request.package_dirs, output);
  if (!root || output != %"$root/builds/lib$(root.basename()).a") return;
  Array names = [];
  foreach (Path package in b.packages) {
    String name = package.basename();
    if (!(name in names)) names.push(name);
  }
  Path record = root.package_import_file();
  String text = names.len() ? %"$("\n".join(names.sort()))\n" : NULL;
  if (!record.is_file() && !text) return;
  if (!record.is_file() || record.read_text() != text)
    Path.publish_files($(record, text));
}

static int _finish_product(Build b) {
  if (b.request.command == <run> && !b.output) b.output = %"$(b.work_dir)/run";
  List inputs = _final_inputs(b);
  ToolAction action = _final_action(b, b.output, inputs);
  Symbol phase = action.phase, int count = inputs.len();
  b.final_at = report_now_us();
  report_progress(phase, 0, 1, b.output);
  String record = _final_record(b);
  int ok = 1;
  uint64_t hash = record ? _action_fingerprint(b, action, inputs, ok) : 0;
  if (ok && _archive_current(b, phase, record, hash))
    return _keep_output(b, phase, count);
  int status = b.request.dry_run ? action.run() : _publish(b, inputs);
  if (status < 0) return _keep_output(b, phase, count);
  if (status || _dsym(b) || _archive_extensions(b)) return 1;
  _report_final(b, phase, count, 0);
  if (record && ok) _state_write(record, hash);
  return 0;
}

/* The generated headers of library targets follow the build's own. */
static void _add_library_dirs(Build b) {
  foreach (List library, b.request.libraries)
    foreach (String unit, library.cdr())
      if (Path.is_x2c_source(unit))
        b.gen_dirs.push(_library_unit_dir(library.car(), unit));
}

/* A unit that includes another unit through a directory, as in
   `#include "lib/inner.x"`, names that unit's generated header by the same
   path from its own generated directory. Copying the header to that path
   lets the include resolve as it does beside the sources. The included unit
   may belong to a library target. */
static void _place_unit_headers(Build b) {
  if (b.request.dry_run) return;
  Map headers = {};
  foreach (List library, b.request.libraries)
    foreach (String unit, library.cdr())
      if (Path.is_x2c_source(unit))
        headers[Path.absolute(unit)] =
          _unit_file(_library_unit_dir(library.car(), unit), unit, ".h");
  foreach (String unit, b.units)
    headers[Path.absolute(unit)] = _unit_file(_unit_dir(b, unit), unit, ".h");
  if (headers.len() < 2) return;
  foreach (String unit, b.units) _place_includes(b, headers, unit);
}

static void _place_includes(Build b, Map headers, String unit) {
  String directory = _unit_dir(b, unit);
  List searched = $(Path.dirname(unit), @(b.request.include_dirs));
  Buffer line = auto Buffer.new();
  foreach (String suffix, %(".h" ".c")) {
    File file = auto File.open(_unit_file(directory, unit, suffix), "r");
    while (file.readline_buffer(line) == <data>) {
      const char *at = line.content.bytes, *end = at + line.len();
      while (at < end) {
        const char *next = memchr(at, '\r', end - at);
        String target = _unit_include(at, next ? next : end);
        if (target) _place_header(headers, searched, directory, target);
        if (!next) break;
        at = next + 1;
      }
    }
  }
}

/* The target of a generated `#include "dir/name.h"` line that reaches a
   header through a directory, or NULL. */
static String _unit_include(const char *start, const char *end) {
  while (start < end && (*start == ' ' || *start == '\t')) start++;
  if (start < end && end[-1] == '\n') end--;
  while (start < end && (end[-1] == ' ' || end[-1] == '\t')) end--;
  if (end - start < 13 || memcmp(start, "#include \"", 10) ||
      memcmp(end - 3, ".h\"", 3)) return NULL;
  start += 10;
  size_t length = end - 1 - start;
  return memchr(start, '/', length) ? String.new_len(start, length) : NULL;
}

/* Copies the generated header of the included unit, found along the include
   search, to `target` under `directory`. */
static void _place_header(
  Map headers, List searched, String directory, String target) {
  String stem = target[:target.len() - 2];
  foreach (String dir, searched) {
    Var header;
    Path base = Path.join(dir, stem);
    if (!headers.try_get(Path.absolute(%"$base.x"), header) &&
        !headers.try_get(Path.absolute(%"$base.xp"), header)) continue;
    Path placed = Path.join(directory, target);
    placed.dirname().make_dirs();
    Path.copy_file(header, placed);
    return;
  }
}

// native compilation

/* One source's compile. A job with a state record first preprocesses into
   `preprocessed`, whose text completes its fingerprint, and compiles only
   when that fingerprint misses. */
static typedef struct CcJob {
  ToolRun execution, ToolAction action;
  String source, object, depfile, state_path, preprocessed;
  uint64_t fingerprint;
  int fingerprinted;
} CcJob;

/* The jobs one build has running, at most `request.jobs`. */
static typedef struct CcPool {
  Build b;
  CcJob *running;
  int count;
} CcPool;

/* Compiles every C source and reports the phase. Returns nonzero when a
   compile failed. */
static int _compile_sources(Build b) {
  if (b.compile_commands != NULL) b.compile_directory = Path.absolute(".");
  CcPool pool = {
    .b = b, .running = xcalloc(b.request.jobs, sizeof(CcJob))};
  b.cc_n = b.c_sources.len();
  b.cc_start = report_now_us();
  int failed = 0;
  foreach (String source, b.c_sources) {
    failed = _add(pool, source);
    if (failed) break;
  }
  while (pool.count) failed |= _wait(pool);
  xfree(pool.running);
  if (failed || !b.cc_n) return failed;
  String noun = b.cc_n == 1 ? "C file" : "C files";
  report_phase(
    <compile>, b.cc_n, noun, b.cc_cached, report_now_us() - b.cc_start);
  return 0;
}

/* Starts compiling `source` once the ready jobs finish, and waits for one
   when every slot is busy. Returns nonzero when a finished job failed. */
static int _add(CcPool &pool, String source) {
  Build b = pool.b;
  report_progress(<compile>, b.cc_done, b.cc_n, source);
  List directories = _include_dirs(b, source);
  CcJob job = _compile_job(b, source, directories);
  if (_reap(pool, 0)) return 1;
  ToolAction step = job.preprocessed ?
    b.toolchain.preprocess_action(source, job.preprocessed, directories) :
    job.action;
  job.execution = step.start();
  pool.running[pool.count++] = job;
  return pool.count >= b.request.jobs && _wait(pool);
}

/* The compile of a generated source searches its own directory first, then
   each generated and package directory once. */
static List _include_dirs(Build b, String source) {
  Array directories = [];
  if (source.startswith(b.gen_root)) directories.push(Path.dirname(source));
  foreach (Var directory, b.gen_dirs)
    if (!(directory in directories)) directories.push(directory);
  return directories.list_free();
}

/* Plans the compile of `source` and records its object and compilation
   database entry. */
static CcJob _compile_job(Build b, String source, List directories) {
  String key = _key(source), object = %"$(b.obj_root)/$key.o";
  if (b.request.compile_only && !b.request.inputs.cdr()) object = b.output;
  else if (b.request.compile_only && !b.request.build_dir)
    object = _object_name(source);
  String depfile = %"$(b.dep_root)/$key.d";
  CcJob job = {
    .action = b.toolchain.compile_action(source, object, depfile, directories),
    .source = source, .object = object, .depfile = depfile};
  b.objects.push(object);
  if (b.compile_commands != NULL)
    b.compile_commands.push(_compile_command(b, job));
  if (!b.state_root) return job;
  job.state_path = _state_path(b, "c", source);
  // Per process: concurrent builds of one project share `dep_root`.
  if (!b.request.dry_run)
    job.preprocessed = %"$(b.dep_root)/$key.$(_process_suffix()).i";
  return job;
}

static String _compile_command(Build b, CcJob job) {
  Map entry = {
    directory: b.compile_directory, file: job.source, output: job.object,
    arguments: job.action.arguments
  };
  return %"  $(Var.json(entry))";
}

/** Publishes collected native compilation entries as one JSON database.
    `commands` holds serialized entries from each completed build target.
    The destination's parent must exist. A failed write preserves the
    existing database, reports a diagnostic, and returns zero.
*/
int Build.write_commands(String path, Array commands) {
  String text = %"[\n$(",\n".join(commands))\n]\n";
  try {
    Path.publish_files($(path, text));
    $progress.build_database_written(path);
    return 1;
  }
  catch %((!or not-found io-fail) *): {}
  $report.build_database_unwritable(path);
  return 0;
}

/* Finishes the ready jobs from slot `i` on. Returns nonzero when one
   failed. */
static int _reap(CcPool &pool, int i) {
  int failed = 0;
  while (i < pool.count) {
    int status = pool.running[i].execution.ready() ? _finish(pool, i) : -1;
    if (status < 0) i++;
    else failed |= status;
  }
  return failed;
}

/* Waits until one job finishes, then finishes the ready jobs after it. A
   lone job uses the ordinary blocking wait; parallel jobs keep their own
   statuses and captures. The short idle delay bounds polling without a
   global child signal handler or consuming another owner's child status. */
static int _wait(CcPool &pool) {
  for (;;) {
    for (int i = 0; i < pool.count; i++) {
      if (pool.count > 1 && !pool.running[i].execution.ready()) continue;
      int status = _finish(pool, i);
      if (status >= 0) return status | _reap(pool, i);
    }
    usleep(1000);
  }
}

/* Finishes the step job `i` runs. A job that is done or failed leaves the
   pool; one whose preprocessing started its compile stays, for -1. */
static int _finish(CcPool &pool, int i) {
  CcJob *at = pool.running + i;
  int status = _finish_job(pool.b, *at);
  if (status < 0) return -1;
  pool.count--;
  memmove(at, at + 1, (pool.count - i) * sizeof(CcJob));
  return status;
}

/* Waits for the step `job` runs. Returns -1 when its preprocessing started
   the compile in the same slot, 1 when it failed, and 0 when it is done. */
static int _finish_job(Build b, CcJob &job) {
  int status = job.execution.wait();
  if (job.preprocessed) {
    int step = _after_preprocess(b, job, status);
    if (step) return step;
  }
  else if (status) return 1;
  else if (job.fingerprinted && !b.request.dry_run)
    _state_write(job.state_path, job.fingerprint);
  b.cc_done++;
  report_progress(<compile>, b.cc_done, b.cc_n, job.source);
  return 0;
}

/* A fingerprint this run cannot read is a cache miss: the source compiles
   and records nothing. Only the preprocessing command itself failing is an
   error, and the C compiler has already said why. Returns -1 when the
   compile starts, 1 on failure, and 0 when the object is current. */
static int _after_preprocess(Build b, CcJob &job, int status) {
  int ok = 1;
  if (!status) job.fingerprint = _compile_fingerprint(b, job, ok);
  unlink(job.preprocessed);
  job.preprocessed = NULL;
  if (status) return 1;
  job.fingerprinted = ok;
  if (ok && _compile_current(b, job)) return 0;
  job.execution = job.action.start();
  return -1;
}

/* The preprocessed text is scratch named for this process, so only what it
   says extends the compile fingerprint. */
static uint64_t _compile_fingerprint(Build b, CcJob &job, int &ok) =>
  fnv_file(
    _action_fingerprint(b, job.action, NULL, ok), job.preprocessed, ok);

static int _compile_current(Build b, CcJob &job) {
  if (access(job.object, R_OK) || access(job.depfile, R_OK)) return 0;
  if (!_state_matches(job.state_path, job.fingerprint)) return 0;
  if (b.request.verbose)
    $progress.build_compilation_cached(job.source);
  b.cc_cached++;
  return 1;
}

// the final action

static List _final_inputs(Build b) {
  Array inputs = [];
  foreach (Var value, b.objects) inputs.push(value);
  foreach (Var value, b.native_inputs) inputs.push(value);
  return inputs.list_free();
}

static ToolAction _final_action(Build b, String output, List inputs) {
  if (b.request.kind == <static-lib>)
    return b.toolchain.archive_action(output, inputs);
  if (b.request.kind == <module>)
    return b.toolchain.module_action(
      output, inputs, Compiler.driver_executable());
  if (b.request.kind == <run-module>)
    return b.request.export_runtime
      ? b.toolchain.runtime_image_action(output, inputs, b.output)
      : b.toolchain.module_action(output, inputs, b.request.loader);
  if (b.request.export_runtime)
    return b.toolchain.runtime_host_action(output, inputs);
  return b.toolchain.link_action(output, inputs);
}

/* The build records a final fingerprint only for a static library. */
static String _final_record(Build b) =>
  b.state_root && b.request.kind == <static-lib> && !b.request.dry_run ?
    _state_path(b, "final", b.output) : NULL;

static int _archive_current(
  Build b, Symbol phase, String record, uint64_t hash) {
  if (!record || access(b.output, R_OK)) return 0;
  if (!_state_matches(record, hash)) return 0;
  if (b.request.verbose)
    $progress.build_final_cached(phase.str(), b.output);
  return 1;
}

/* The published output stays: every input counts as cached, and the build
   succeeds. */
static int _keep_output(Build b, Symbol phase, int count) {
  b.final_cached = 1;
  _report_final(b, phase, count, count);
  return 0;
}

static void _report_final(
  Build b, Symbol phase, int count, int cached) {
  report_progress(phase, 1, 1, b.output);
  report_phase(
    phase, count, _input_noun(phase, count), cached,
    report_now_us() - b.final_at);
}

static String _input_noun(Symbol phase, int count) {
  if (phase == <archive>) return count == 1 ? "object" : "objects";
  return count == 1 ? "input" : "inputs";
}

/* The tool writes the output in an exclusively created private sibling
   directory, and rename puts it in place; the fingerprint and the receipts
   use the output's own path. The staged file keeps the output's basename,
   which a linker may record in the file (the macOS ad-hoc signature does),
   so its bytes carry no process-specific name. Returns -1 when a relinked
   module is unchanged, and reports and returns 1 when the output's directory
   cannot hold the staging directory. */
static int _publish(Build b, List inputs) {
  String name = Path.basename(b.output), parent = Path.dirname(b.output);
  String template = Path.join(parent, %".$name.tmp.XXXXXX");
  char *buffer = xmemdup(template, template.len() + 1);
  String staging = NULL;
  try {
    if (!mkdtemp(buffer)) File.path_error("build temporary", parent, errno);
    staging = String.new(buffer);
  }
  catch %((!or not-found io-fail) *detail): {
    long error = detail.assoc(<"errno">);
    $report.build_output_unwritable(b.output, strerror((int) error));
    return 1;
  }
  String staged = %"$staging/$name";
  int status = _replace(b, _final_action(b, staged, inputs), staged);
  Path.remove_tree(staging);
  if (status < 0 && b.request.verbose)
    $progress.build_link_unchanged(b.output);
  return status;
}

/* A module relinks even when its named operands are unchanged: -L/-l can
   select an archive whose bytes changed. An identical module keeps the
   published file, so consumers can reuse their translations. */
static int _replace(Build b, ToolAction action, String staged) {
  if (action.run()) return 1;
  if ((b.request.kind == <module> || b.request.kind == <run-module>) &&
      _same_file_bytes(staged, b.output))
    return -1;
  if (!rename(staged, b.output)) return 0;
  $report.build_replace_failed(b.output, strerror(errno));
  return 1;
}

static int _same_file_bytes(String first, String second) {
  FILE *left = fopen(first, "rb");
  if (!left) return 0;
  defer fclose(left);
  FILE *right = fopen(second, "rb");
  if (!right) return 0;
  defer fclose(right);
  unsigned char a[16384], b[16384];
  for (;;) {
    size_t na = fread(a, 1, sizeof(a), left);
    size_t nb = fread(b, 1, sizeof(b), right);
    if (na != nb || memcmp(a, b, na)) return 0;
    if (na < sizeof(a)) return !ferror(left) && !ferror(right);
  }
}

// companion artifacts

/* A mapped macOS debug build keeps its symbols in a companion dSYM. */
static int _dsym(Build b) {
  if (!_mapped_debug(b)) return 0;
  String output = b.output, symbols = %"$output.dSYM";
  return ToolAction.new(
    <dsym>, $("dsymutil", output, "-o", symbols), b.request.verbose,
    b.request.dry_run).run();
}

/* Native flags are ordered: an explicit -g0 can override a profile's -g. */
static int _mapped_debug(Build b) {
#ifdef __APPLE__
  if (!b.request.source_map || b.request.kind == <static-lib>) return 0;
  List levels = %(
    "-g" "-g1" "-g2" "-g3" "-ggdb" "-ggdb1" "-ggdb2" "-ggdb3"
    "-gline-tables-only" "-gmlt");
  int enabled = 0;
  foreach (String flag, b.toolchain.cc_args)
    if (flag in %("-g0" "-ggdb0")) enabled = 0;
    else if (flag in levels || flag.startswith("-gdwarf")) enabled = 1;
  return enabled;
#else
  return 0;
#endif
}

/* A compiler that links packages in keeps their objects beside it, in an
   archive named by its identity, and their headers, for the project meta
   helper to compile and link against. */
static int _archive_extensions(Build b) {
  if (!b.request.extensions || b.request.dry_run) return 0;
  String directory = %"$(b.output).extensions";
  if (Path.exists(directory)) Path.remove_tree(directory);
  String include = %"$directory/include";
  Path.make_dirs(include);
  Map sources = {};
  foreach (String package, b.request.extensions)
    _extension_sources(b, package, include, sources);
  Array objects = [], int i = 0;
  foreach (String source, b.c_sources) {
    if (source in sources) objects.push(b.objects[i]);
    i++;
  }
  String identity = Path.content_identity(b.output);
  return b.toolchain.archive_action(
    %"$directory/$identity.a", objects.list_free()).run();
}

/* Adds the C sources of `package`'s units to `sources` and copies the
   headers of its x2c units into `include`. */
static void _extension_sources(
  Build b, String package, String include, Map sources) {
  String root = %"$(Path.absolute(package))/src/";
  foreach (String input, b.request.inputs) {
    if (!input.startswith(root)) continue;
    if (input.endswith(".c")) {
      sources[input] = 1;
      continue;
    }
    String directory = b.generated_dir(input);
    sources[_unit_file(directory, input, ".c")] = 1;
    Path.write_text(
      _unit_file(include, input, ".h"),
      Path.read_text(_unit_file(directory, input, ".h")));
  }
}

// receipts

/** Prints the completed build receipt and artifact details when enabled. */
void Build.report_success(Build b) {
  if (b.request.command == <run> && !b.request.quiet &&
      !b.request.verbose && !b.request.debugging && !b.request.dry_run &&
      !b.request.inspects())
    fprintf(stderr, "%s\n", _headline(b));
  if (!report_receipts()) return;
  report_line(<success>, _headline(b));
  if (b.xlat_n) report_generated(b.xlat_n, b.gen_bytes);
  if (b.cc_n) {
    int n = b.request.jobs;
    String jobs = n == 1 ? "1 job" : %"$n jobs";
    $progress.build_compiler_used(b, jobs);
  }
  if (!b.request.compile_only) report_line(<muted>, _final_tool(b));
  $progress.build_intermediates(b);
  if (b.request.compile_only) return;
  String size = report_size(Path.regular_bytes(b.output));
  $progress.build_output_size(b, size);
  if (_mapped_debug(b))
    $progress.build_debug_symbols(b);
}

static String _headline(Build b) {
  String duration = report_duration(report_now_us() - b.started_at);
  String cache = _all_cached(b) ? " (up to date)" : "";
  String label = b.request.label ? %" target '$(b.request.label)'" : "";
  String built = %"Built$label", tail = %"in $duration$cache";
  if (!b.request.compile_only)
    return %"$built $(TargetKind.of(b.request.kind).noun) $(b.output) $tail";
  int objects = b.objects.len();
  if (objects == 1) return %"$built object $(b.output) $tail";
  String directory = b.request.build_dir ? b.obj_root : ".";
  return %"$built $objects object files in $directory $tail";
}

static int _all_cached(Build b) {
  if (b.xlat_n && b.xlat_cached != b.xlat_n) return 0;
  if (b.cc_n && b.cc_cached != b.cc_n) return 0;
  if (!b.request.compile_only && !b.final_cached) return 0;
  return b.xlat_n || b.cc_n || b.final_cached;
}

static String _final_tool(Build b) =>
  b.request.kind == <static-lib> ?
    %"  Archived with $(b.toolchain.ar)" : %"  Linked with $(b.toolchain.cc)";

static String _retention(Build b) {
  if (!b.temporary) return "retained";
  if (b.request.command == <run>) return "temporary; removed after run";
  return "temporary; removed after build";
}

// running and cleanup

/** Runs the built output with the request's arguments and returns its status.
    A dry run prints the action without launching the program.
*/
int Build.run_program(Build b) {
  if (b.request.verbose && !b.request.quiet) $progress.build_running(b);
  String executable = Path.absolute(b.output);
  ToolAction action = ToolAction.new(
    <run>, $(executable, @(b.request.run_args)), b.request.verbose,
    b.request.dry_run);
  action.as_program();
  return action.run();
}

/** Removes the temporary work tree after a successful real build.
    Failed builds, retained directories, and dry runs are left untouched; a
    removal failure emits a warning and is not returned to the caller.
*/
void Build.cleanup(Build b, int success) {
  if (!success || !b.temporary || b.request.dry_run) return;
  try Path.remove_tree(b.work_dir);
  catch %(io-fail *):
    $warn.build_cleanup_failed(b.work_dir);
}

// scripts

/** Returns the local `.x` files a script unit includes, which the script's
    program must translate and link. The script's translation depfile already
    lists every file the translation read, so helpers of helpers appear too.
    Runtime and package sources are excluded; their objects are archived.
    Compiler support under `etc/` has no program objects. Its `syntax/`
    directory instead contains ordinary runtime helpers for syntax tools.
*/
List Build.script_helpers(Build b) {
  String script = b.request.inputs.car(), root = x2c_get_root();
  List excluded = %("$root/lib/" "$root/include/" "$root/builds/")
    .append(b.request.package_roots().map(%!(dir) => %"$dir/"));
  List prelude = Compiler.prelude_dependencies();
  String support = %"$root/etc/", syntax = %"$root/etc/syntax/";
  String depfile = _unit_file(_unit_dir(b, script), script, ".d");
  Array candidates = [], helpers = [];
  foreach (String path, _depfile_inputs(depfile)) {
    if (path.startswith("search:") || !Path.is_x2c_source(path) ||
        path in candidates || path in prelude) continue;
    if (path.startswith(support) && !path.startswith(syntax)) continue;
    if (excluded.any(%!(String prefix) => path.startswith(prefix))) continue;
    candidates.push(path);
  }
  Map members = _script_members(b, candidates);
  String self = Path.absolute(script);
  foreach (String path, candidates) {
    if (path == self || path in members) continue;
    helpers.push(path);
    b.xlat_n++;
  }
  return helpers.list_free();
}

/* A module member is a content prerequisite, already translated in its
   entry. Ordinary included helpers can live beside those members. */
static Map _script_members(Build b, List candidates) {
  Compiler c = Compiler.new();
  c.sources = b.request.sources;
  Map members = {};
  foreach (String path, candidates) {
    String text = NULL;
    if (!c.read_source(path, text)) continue;
    ModuleSource module = c.module_source(path, text);
    if (module) members.merge(module.members);
  }
  return members;
}

/** Moves a script's built executable, and its debug symbols on macOS, to
    `executable`, which becomes the build's output for its receipt, and
    records what it was built from, so
    `CliRequest.script_current` can reuse it. The record lists the script's
    translation and compile prerequisites, package archives, the libraries
    its `-l` selections may name, the runtime archive, and the directories
    the build searched. A `-l` selection that names no file in those
    directories, or a file changed during the build, records nothing, so
    that executable rebuilds through retained translation and object state.
    Raises: `<io-fail>` when the executable cannot be moved.
*/
void Build.publish_script(Build b, String executable) {
  Path.move_to(b.output, executable);
  if (_mapped_debug(b)) {
    Path symbols = %"$executable.dSYM";
    symbols.remove_tree();
    Path.move_to(%"$(b.output).dSYM", symbols);
  }
  b.output = executable;
  unlink(%"$(b.state_root)/script");
  List files = _script_files(b), libraries = NULL;
  List directories = _script_directories(b, files);
  if (!_script_libraries(b, directories, libraries)) return;
  files = files.append(libraries);
  List paths = files.append(directories);
  int ok = 1;
  uint64_t hash = _script_fingerprint(b.request, b.toolchain.cc, paths, ok);
  if (ok && _files_unchanged(b, files))
    _state_write_lines(%"$(b.state_root)/script", hash, paths);
}

static List _script_files(Build b) {
  Array files = [];
  foreach (String input, b.request.inputs) {
    files.push(input);
    if (!Path.is_x2c_source(input)) continue;
    String depfile = _unit_file(_unit_dir(b, input), input, ".d");
    foreach (String path, _depfile_inputs(depfile)) files.push(path);
  }
  foreach (String source, b.c_sources)
    foreach (String path, _depfile_inputs(%"$(b.dep_root)/$(_key(source)).d"))
      files.push(path);
  foreach (Var path, b.native_inputs) files.push(path);
  foreach (Path package in b.packages) {
    Path imports = package.package_import_file();
    if (imports.is_file()) files.push(imports);
    files.push(%"$package/builds/$(package.basename()).native.rsp");
  }
  foreach (String arg, b.toolchain.ld_args)
    if (Path.is_file(arg)) files.push(Path.absolute(arg));
  files.push(b.toolchain.runtime_lib);
  return files.list_free();
}

/* Every directory a compile or link of the script searches: explicit include
   and library options, `LIBRARY_PATH`, the compiler's own search lists, and
   the directory of each prerequisite, where quoted includes look first. */
static List _script_directories(Build b, List prerequisites) {
  Array directories = [];
  foreach (Path package in b.packages) directories.push(package);
  foreach (Var directory, b.request.include_dirs) directories.push(directory);
  directories.push(b.toolchain.include_dir);
  _add_option_dirs(directories, b.toolchain.cc_args);
  _add_option_dirs(directories, b.toolchain.ld_args);
  foreach (String directory, Env.get("LIBRARY_PATH").split(":"))
    if (directory) directories.push(directory);
  foreach (String path, prerequisites)
    if (!path.startswith("search:")) directories.push(Path.dirname(path));
  foreach (Var directory, b.toolchain.search_directories())
    directories.push(directory);
  return _search_entries(b, directories);
}

/* An option's directory is joined to its flag or is the next argument. */
static void _add_option_dirs(Array directories, List args) {
  for (List p = args; p; p = p.cdr()) {
    String arg = p.car();
    foreach (String flag, %("-I" "-iquote" "-isystem" "-idirafter" "-L")) {
      if (!arg.startswith(flag)) continue;
      if (arg.len() > flag.len()) directories.push(arg[flag.len():]);
      else if (p.cdr()) directories.push(p.cadr());
      break;
    }
  }
}

/* Each directory once, absolute and ending in `/`, outside the work
   directory. */
static List _search_entries(Build b, Array directories) {
  Array unique = [];
  String work = Path.absolute(b.work_dir);
  foreach (Var value, directories) {
    String directory = Path.absolute(value);
    if (directory.startswith(work)) continue;
    String entry = directory.endswith("/") ? directory : %"$directory/";
    if (!(entry in unique)) unique.push(entry);
  }
  return unique.list_free();
}

/* The files each `-l` selection may name: `lib<name>` with a library
   suffix in a searched directory. The linker links one of them, so the
   record holds them all and a replaced library rebuilds the script. A
   selection that names none returns 0. */
static int _script_libraries(Build b, List directories, List &libraries) {
  Array found = [];
  foreach (String arg, b.toolchain.ld_args)
    foreach (String part, arg.split(",")) {
      if (!part.startswith("-l")) continue;
      if (!_add_library_files(found, directories, part[2:])) return 0;
    }
  libraries = found.list_free();
  return 1;
}

/* Adds each file `-l<name>` may name in `directories` to `found` and
   returns how many it added. */
static int _add_library_files(Array found, List directories, String name) {
  int count = 0;
  foreach (String directory, directories)
    foreach (String suffix, %(".tbd" ".dylib" ".so" ".a")) {
      String path = %"$(directory)lib$name$suffix";
      if (!Path.is_file(path)) continue;
      found.push(path);
      count++;
    }
  return count;
}

/** Reports whether the script executable under `directory` still matches
    everything recorded when it was built.
*/
int CliRequest.script_current(CliRequest request, String directory) {
  String record = %"$directory/.x2c-state/script", text = NULL;
  if (access(%"$directory/run", X_OK) || !SourceView.read(NULL, record, text))
    return 0;
  List lines = text.split_lines();
  String cc = Toolchain.new(request).cc;
  int ok = 1;
  uint64_t hash = _script_fingerprint(request, cc, lines.cdr(), ok);
  return ok && _state_matches(record, hash);
}

/* A script's executable is reused without translating, preprocessing, or
   linking, so its fingerprint covers everything those steps would read: the
   request's options, the environment the C compiler and linker consult, the
   contents of every recorded file, and the modification time of every
   recorded directory. */
static uint64_t _script_fingerprint(
  CliRequest request, String cc, List prerequisites, int &ok) {
  uint64_t hash = _state_base(request, cc, ok);
  hash = _state_text(hash, "script");
  hash = _state_list(hash, request.inputs);
  hash = _translation_options(hash, request, ok);
  hash = _state_list(hash, request.ld_args);
  hash = _state_text(hash, Env.get("LIBRARY_PATH"));
  foreach (String path, prerequisites) hash = _state_entry(hash, path, ok);
  return hash;
}

/* Include-search facts track absence and resolved identity. Native search
   directories end in `/` and use their modification time, which changes
   when a header or library is added. */
static uint64_t _state_entry(uint64_t hash, String path, int &ok) {
  if (path.startswith("search:")) {
    String candidate = path[7:];
    String found = SourceView.exists(NULL, candidate) ?
      Path.absolute(candidate) : "absent";
    return _state_text(_state_text(hash, path), found);
  }
  if (!path.endswith("/")) return _state_file(hash, path, ok);
  String time =
    Path.is_dir(path) ? "%.9f".printf(Path.modified_time(path)) : "absent";
  return _state_text(_state_text(hash, path), time);
}

/* fingerprints

   Every fingerprint starts with the state format, the project or
   direct-build seed, and the compiler and tool contents. Translation adds
   its request modes and depfile inputs, native actions add arguments and
   input contents, and C compilation adds its preprocessor output, so
   changed include resolution and conditional availability count. A missing
   or unreadable input clears `ok`. */

static uint64_t _state_base(CliRequest request, String tool, int &ok) {
  uint64_t hash = FNV_OFFSET_BASIS;
  hash = _state_text(hash, "x2c-state-v1");
  hash = _state_text(hash, request.state_seed);
  String compiler = Compiler.identity();
  if (!compiler) ok = 0;
  hash = _state_text(hash, compiler);
  if (!_command_identity) ok = 0;
  hash = _state_text(hash, _command_identity);
  hash = _state_tool(hash, tool, ok);
  return hash;
}

static uint64_t _action_fingerprint(
  Build b, ToolAction action, List inputs, int &ok) {
  uint64_t hash = _state_base(b.request, action.arguments.car(), ok);
  hash = _state_text(hash, action.phase);
  hash = _state_list(hash, action.arguments);
  foreach (String input, inputs) hash = _state_file(hash, input, ok);
  return hash;
}

/* Null text uses 0xff, present text ends with NUL, and each List ends with
   0xfe. These separators distinguish adjacent ordered fingerprint fields. */
static uint64_t _state_text(uint64_t hash, String text) {
  if (!text) return fnv_bytes(hash, "\xff", 1);
  hash = fnv_bytes(hash, text, strlen(text));
  return fnv_bytes(hash, "\0", 1);
}

static uint64_t _state_list(uint64_t hash, List values) {
  foreach (String value, values) hash = _state_text(hash, value);
  return fnv_bytes(hash, "\xfe", 1);
}

static uint64_t _state_file(uint64_t hash, String path, int &ok) =>
  fnv_file(_state_text(hash, path), path, ok);

static uint64_t _state_tool(uint64_t hash, String tool, int &ok) {
  String path = "/" in tool ? tool : Env.find_program(tool);
  if (path) return _state_file(hash, path, ok);
  ok = 0;
  return _state_text(hash, tool);
}

static uint64_t _state_dependencies(uint64_t hash, String depfile, int &ok) {
  List inputs = _depfile_inputs(depfile);
  if (!inputs) ok = 0;
  foreach (String input, inputs) hash = _state_entry(hash, input, ok);
  return hash;
}

static List _depfile_inputs(String depfile) {
  String text = NULL;
  if (!SourceView.read(NULL, depfile, text)) return NULL;
  List paths = translation_depfile_parse(text);
  long search = text.find("\n# x2c-search:");
  if (search >= 0)
    foreach (String candidate, translation_depfile_parse(text[search + 1:]))
      paths = cons(%"search:$candidate", paths);
  return paths;
}

// state records

static int _state_matches(String path, uint64_t hash) {
  try {
    File file = auto File.open(path, "r");
    struct stat info;
    if (file.stat(&info) || !S_ISREG(info.st_mode) ||
        info.st_size > INT_MAX - 1)
      return 0;
    Buffer line = auto Buffer.new();
    if (file.readline_buffer(line) != <data>) return 0;
    String expected = _state_line(hash);
    size_t length = expected.len();
    if (line.len() < length || !line.startswith(expected)) return 0;
    if (line.len() > length && line[length] != '\r' && line[length] != '\n')
      return 0;
    while (file.readline_buffer(line) == <data>) {}
    return 1;
  }
  catch %((!or not-found io-fail bad-arg size-limit) *): return 0;
}

static String _state_line(uint64_t hash) =>
  "x2c-state-v1 %016llx".printf((unsigned long long) hash);

static void _state_write(String path, uint64_t hash) =>
  _state_write_lines(path, hash, NULL);

/* A write is best effort and publishes through a temporary and rename.
   Lines after the fingerprint list the files it covers, for a reader that
   must check it without rebuilding the list. */
static void _state_write_lines(String path, uint64_t hash, List lines) {
  Buffer out = auto Buffer.new();
  out.write(_state_line(hash));
  out.write_char('\n');
  foreach (String line, lines) {
    out.write_len(line, line.len());
    out.write_char('\n');
  }
  String text = out;
  try Path.publish_files($(path, text));
  catch %((!or not-found io-fail) *): {}
}

/* Whether every file the build read still carries the contents it read. A
   fingerprint is taken after the work it describes, so a file written while
   the build ran would record contents the artifact was not built from.
   Recording nothing leaves the artifact in place and rebuilds it next time.
   Every caller asks after hashing, never before: a write that reached the
   hash has already moved the modification time this reads. The build's own
   output under the work directory is not one of those files. */
static int _files_unchanged(Build b, List files) {
  String work = %"$(Path.absolute(b.work_dir))/";
  foreach (String path, files) {
    if (path.startswith("search:")) path = path[7:];
    if (Path.absolute(path).startswith(work)) continue;
    if (Path.is_file(path) && Path.modified_time(path) >= b.started_wall)
      return 0;
  }
  return 1;
}

/* Wall-clock seconds in the scale `Path.modified_time` reports, so a build
   can tell whether a file it read has been written since it started. */
static double _wall_seconds(void) {
  struct timespec now;
  if (clock_gettime(CLOCK_REALTIME, &now)) return 0;
  return (double) now.tv_sec + (double) now.tv_nsec / 1e9;
}

/* Captured above command and target Contexts, once per process. */
static String _command_identity;

/** Captures the workflow executable whose behavior participates in reuse. */
void Build.initialize(void) {
  _command_identity = Path.content_identity(x2c_get_executable());
}
