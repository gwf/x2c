/*  meta-project.x -- the project meta build

    Copyright (c) 2026 Gary William Flake.

    Before a translation starts, the bodied `meta` functions its inputs
    reach are compiled into one helper program linked against the runtime,
    which the translation then calls (`src/meta-helper-client.x`). They
    come from ordinary source units reached directly, by includes, or by
    packages. Meta code under the x2c root's `lib`, `src`, and `etc` is the
    compiler's own, linked into it.

    Each reached source unit gets its own table and native object.
    Public functions link between units; static helpers stay with their
    provider. The helper is cached under the x2c cache root,
    keyed by the SHA-256 of those sources, the compiler stamp, the C
    compiler's identity, and the flags, and is built again when a file its
    build read, x2c source or C header, changes.
*/

#pragma once
#include "frontend.x"

#include "datum.x"
#include "digest.x"
#include "deps.x"
#include "meta-helper-client.x"
#include "utils.x"
#include "toolchain.x"
#include <string.h>
#include <unistd.h>

// preparing the helper

/* One project meta build. The Kth owner parses into table K.
   A build records the files it reads in `deps` and
   the result of each table in the fields after it; `uncovered` marks a
   failure that depends on something `deps` does not record. */
static typedef struct Helper {
  Frontend frontend, Array owners, Map packages;
  Toolchain toolchain, String include, identity, directory;
  List flags, Array modules;
  Map deps, before, prev_deps, before_c, before_h;
  Array groups, built, failures, objects, int changed, uncovered;
} Helper;

// reaching meta code

/* The scan of one input. `units` keeps include order, `required` marks
   the units needed even when the input has no meta code of its own,
   `seen` holds each file's result bits, and
   `packages` the root of each package imported. */
static typedef struct Scan {
  CliRequest request, Compiler c, Array units, Map seen, packages, required;
  List includes, int depth;
} Scan;

/** Builds the helper that runs the project `meta` functions `inputs`
    reach, or finds it in the cache, and makes it the one their translation
    calls. Inputs that reach none use no helper. A group or helper that
    does not build is reported at the first call that needs it.
*/
void Frontend.prepare_meta(Frontend f, List inputs) {
  Compiler.use_meta_helper(_build_meta(f, inputs));
}

/** Returns the next token of `tokens` at file scope, outside every brace,
    or the end. `depth` keeps the brace depth between calls, from 0.
*/
Token Compiler.next_file_scope(Tokenizer tokens, int &depth) {
  Token token = tokens.next();
  for (; token.type != <eof>; token = tokens.next())
    switch (token.type) {
      case <"{">: case <"%{">: case <"${">: depth++; break;
      case <"}">: depth--; break;
      default: if (!depth) return token;
    }
  return token;
}

// helper build

/* Builds an independent helper for the meta functions `inputs` reach; the
   caller owns it. */
static MetaHelper _build_meta(Frontend f, List inputs) {
  Helper h = {
    .frontend = f, .owners = [],
    .packages = {}, .deps = {}, .before = {}, .groups = [], .built = [],
    .failures = [], .objects = []};
  if (_support_unit(inputs))
    return MetaHelper.new(NULL, NULL, NULL);
  _scan(h, inputs);
  String include = NULL, cc = Compiler.meta_cc(include);
  String root = Compiler.cache_root(), stamp = Compiler.module_stamp();
  if (!h.owners.len() || !cc || !root || !stamp)
    return MetaHelper.new(NULL, NULL, NULL);
  h.toolchain = Toolchain.for_meta(cc);
  String compiler = Compiler.meta_cc_identity(cc);
  h.include = include;
  h.flags = _group_flags(f.request, h.packages);
  _package_native(h);
  _resolve_search_libs(h);
  h.modules = _modules(f.request, h.packages);
  h.identity = _identify(h, stamp, compiler);
  h.directory = _directory(root, h.identity, h.owners);
  return _use(h, _manifest(h));
}

/* The manifest of the helper in the build directory: the one a previous
   build left while every file it read is unchanged, or a new build's. One
   process at a time does either, under the directory's lock. */
static List _manifest(Helper &h) {
  Path.make_dirs(h.directory);
  int lock = Path.lock_file(%"$(h.directory)/lock", 1);
  defer close(lock);
  List manifest = _current(h.directory);
  return manifest ? manifest : _build(h);
}

// building the helper

/* Parses each owner into the group of its table, compiles dirty groups
   (in parallel when requested), and links the helper, keeping what an
   earlier build left when it is unchanged. The parses collect included
   files with placeholders for their meta calls, so translation collects
   those files again. Returns the manifest the build writes. */
static List _build(Helper &h) {
  int count = h.owners.len() + 1;
  h.prev_deps = _manifest_deps(h.directory);
  h.before_c = {};
  h.before_h = {};
  for (int index = 0; index < count; index++) {
    String base = _base(h, index);
    h.before[index] = _digest(%"$base.o");
    h.before_c[index] = _digest(%"$base.c");
    h.before_h[index] = _digest(_header(h, index));
    _clear(base);
  }
  foreach (String path in %(@(h.owners) @(h.modules) @(_loop_sources())))
    h.deps[path] = 1;
  Compiler.use_meta_build_directory(h.directory, h.owners);
  int index = 1;
  foreach (String owner in h.owners) _parse(h, owner, index++);
  Compiler.use_meta_build_directory(NULL, NULL);
  _compile_groups(h, count);
  Compiler.forget_provisional_entries();
  return _write_manifest(h, _link(h, count));
}

/* Whether `inputs` is the helper's own loop unit, which `_support`
   translates in the cache. It calls no project meta code, and a helper
   built for it would wait on the translation that builds it, as one would
   when an edited `lib/meta.x` it includes leaves the linked copies stale. */
static int _support_unit(List inputs) {
  if (inputs.len() != 1) return 0;
  String root = Compiler.cache_root();
  return root && Path.absolute(inputs.car()).startswith(
    %"$(Path.absolute(root))/meta/support-");
}

/* Each owner with a group calls its table, and a table or a helper that
   does not build keeps its reason for the first call that needs it. */
static MetaHelper _use(Helper &h, List manifest) {
  Map failures = {}, units = {}, groups = {};
  foreach (int index in manifest.assoc(<groups>)) groups[index] = 1;
  foreach (List row in manifest.assoc(<failures>))
    failures[row.car()] = row.cadr();
  int index = 1;
  foreach (String owner in h.owners) {
    if (index in groups) units[owner] = index;
    index++;
  }
  String failure = manifest.assoc(<failure>);
  if (failure.len()) failures[-1] = failure;
  return MetaHelper.new(
    failure.len() ? NULL : %"$(h.directory)/helper", failures, units);
}

/* Each input or included file with meta code becomes an owner, so the
   constants it computes run in its own table when a unit collects it.
   Its path is canonical, as collection spells it. */
static void _scan(Helper &h, List inputs) {
  Map owned = {};
  h.frontend.package_includes = NULL;
  Compiler c = Compiler.new();
  c.sources = h.frontend.request.sources;
  c.include_dirs = h.frontend.include_dirs;
  foreach (String input in inputs) {
    String path = Path.absolute(input);
    Scan s = {
      .request = h.frontend.request, .c = c, .units = [], .seen = {},
      .packages = h.packages, .required = {}};
    int meta = _file(s, path);
    if (s.includes) {
      if (!h.frontend.package_includes) h.frontend.package_includes = {};
      h.frontend.package_includes[path] = s.includes;
      foreach (String unit in s.units)
        h.frontend.package_includes[unit] = s.includes;
    }
    if (!meta) continue;
    if (meta & 1) _own(h, path, owned);
    foreach (String unit in s.units)
      if ((meta & 1) || unit in s.required) _own(h, unit, owned);
  }
  Compiler.forget_provisional_entries();
}

static void _own(Helper &h, String path, Map owned) {
  if (path in owned) return;
  owned[path] = 1;
  h.owners.push(path);
}

/* Reads each file once. Bit 1 marks its own file-scope meta code; bit 2
   marks project meta code its includes or packages reach. An
   unfinished scan has neither bit, so cycles stop at their open file. */
static int _file(Scan &s, String path) {
  Var found;
  if (s.seen.try_get(path, found)) return found;
  s.seen[path] = 0;
  if (_compiler_owns(path) && s.c.linked_meta_provider_current(path))
    return 0;
  String text = NULL;
  if (!s.request.sources.read(path, text)) return 0;
  text = _module_text(s, path, text);
  Tokenizer tokens = Tokenizer.new(text, <x2c>);
  tokens.layout = Path.is_layout_source(path);
  tokens.scan();
  int meta;
  with (s.depth = s.depth + 1) {
    meta = _file_scope(s, tokens, Path.dirname(path));
  }
  if ((meta & 1) && _compiler_owns(path) &&
      (Compiler.is_prelude_source(path) ||
       s.c.linked_meta_definitions_current(path))) meta &= ~1;
  s.seen[path] = meta;
  return meta;
}

/* Only file-scope tokens count. Each arm reads the tokens that follow its
   word. */
static int _file_scope(Scan &s, Tokenizer tokens, String directory) {
  int depth = 0, meta = 0;
  for (Token token = Compiler.next_file_scope(tokens, depth);
       token.type != <eof>; token = Compiler.next_file_scope(tokens, depth)) {
    String word = token.text;
    if (word == "meta") meta |= _marker(token);
    else if (word == "import") meta |= _package(s, tokens) ? 2 : 0;
    else if (token.type == <preproc>)
      meta |= _include(s, word, directory) ? 2 : 0;
  }
  return meta;
}

/* The resolved entry follows the ordinary source-provider path. */
static int _package(Scan &s, Tokenizer tokens) {
  String name = _quoted(tokens.next()), root = NULL;
  String entry = name ? s.request.sources.package_entry(
    s.request.package_roots(), name, root) : NULL;
  if (!entry) return 0;
  if (!(root in s.packages)) {
    String response = %"$root/builds/$name.native.rsp";
    CliRequest native = Path.is_file(response) ?
      CliRequest.package_options(response, root) : NULL;
    s.packages[root] = (void *) native;
  }
  CliRequest native = s.packages[root].pointer();
  if (native)
    foreach (String dir in native.include_dirs)
      if (!(dir in s.c.include_dirs) && !(dir in s.includes))
        s.includes = s.includes.append($(dir));
  int meta;
  List dirs = s.request.include_dirs.append(
    native ? native.include_dirs : NULL);
  with (s.request.include_dirs = dirs) {
    meta = _file(s, entry);
  }
  _unit(s, entry, 1);
  return !!meta;
}

/* A direct runtime include of a consumer need not join its helper.
   Keep packages, meta providers and all nested includes: a provider
   may use ordinary types or native definitions. Record every edge,
   even when the consumer already scanned the same file. */
static void _unit(Scan &s, String path, int required) {
  String unit = Path.resolved_absolute(path);
  s.units.push(unit);
  if (required || s.depth > 1) s.required[unit] = 1;
}

static int _include(Scan &s, String directive, String directory) {
  int angle = 0;
  String target = Compiler.preproc_include_target(directive, angle);
  if (!target || !(target.endswith(".x", ".xp"))) return 0;
  String file = s.request.sources.resolve_include(
    s.request.include_dirs, directory, target, angle);
  if (!file) return 0;
  String path = Path.absolute(file);
  int rooted = _compiler_owns(path);
  int meta = _file(s, path);
  if (!rooted || (meta & 1)) _unit(s, path, meta);
  return !!meta;
}

/* The file's text with its module block spliced. A malformed block leaves
   the text as written, for translation to report. */
static String _module_text(
  Scan &s, String path, String text) {
  Compiler c = s.c;
  ModuleSource module = NULL;
  DiagnosticsHold hold = c.diagnostics.hold();
  with (c.recovery_depth = c.recovery_depth + 1) {
    try module = c.module_source(path, text);
    catch %(malformed *): module = NULL;
  }
  c.diagnostics.release(hold, 0);
  return module ? module.text : text;
}

/* Only a body or initializer needs a helper. Prototypes and protocol
   adoptions use their native supplier. In `meta native name(`, `native`
   is a type rather than the explicit native marker. */
static int _marker(Token token) {
  token = Token.skip_trivia(token + 1);
  if (token.text == "native") {
    Token name = Token.skip_trivia(token + 1);
    if (name.type == <eof> ||
        Token.skip_trivia(name + 1).type != <(>) return 0;
  }
  int depth = 0;
  for (; token.type != <eof>; token++) {
    Symbol kind = token.type;
    if (!depth) {
      if (kind == <;>) return 0;
      if (kind == <"{"> || kind == <"=>"> || kind == <"=">) return 1;
    }
    if (kind == <(> || kind == <[>) depth++;
    else if (kind == <)> || kind == <]>) depth--;
  }
  return 0;
}

/* The text between a string token's quotes. */
static String _quoted(Token token) =>
  token.len >= 2 && token.text[0] == '"'
    ? String.new_len(token.text + 1, token.len - 2).unescape() : NULL;

static int _compiler_owns(String path) {
  String root = x2c_get_root();
  foreach (String directory in %("lib" "src" "etc"))
    if (path.startswith(%"$root/$directory/")) return 1;
  return 0;
}

// the cache key

/* A unit's group includes what the unit includes: the request's C
   directories and each imported package's headers. A package linked into
   the compiler uses the headers of its build. */
static List _group_flags(CliRequest request, Map packages) {
  List includes = request.include_dirs.map(%!(dir) => $("-I", dir)).flatten();
  List flags = %(@includes @(_host_args(request.cc_args)));
  foreach ((String root, Var _) in packages)
    flags = $(@flags, "-iquote", %"$root/builds", "-iquote", %"$root/src");
  String archive = Compiler.extension_archive();
  if (archive)
    flags = $("-iquote", %"$(Path.dirname(archive))/include", @flags);
  return flags;
}

/* A provider compiled into the helper has the package's foreign native
   dependencies. Its own archive is not linked: the groups define its code. */
static void _package_native(Helper &h) {
  foreach ((String root, Var options) in h.packages) {
    CliRequest native = options.pointer();
    if (!native) continue;
    String name = Path.basename(root);
    String response = %"$root/builds/$name.native.rsp";
    h.flags = h.flags.append(_host_args(native.cc_args));
    h.toolchain.ld_args = h.toolchain.ld_args.append(native.ld_args);
    h.deps[response] = 1;
    foreach (String path in native.ld_args)
      if (Path.is_file(path)) h.deps[Path.absolute(path)] = 1;
  }
}

/* Resolves `-l` selections against explicit `-L` directories and
   `LIBRARY_PATH` in host linker order, recording absent earlier candidates
   and resolved files in `h.deps`. System `-l` flags absent from those
   directories are left unresolved so unchanged builds skip relinking. */
static void _resolve_search_libs(Helper &h) {
  if (!h.toolchain.ld_args) return;
  Array tokens = auto _linker_tokens(h.toolchain.ld_args);
  Array dirs = auto _library_dirs(tokens);
  if (!dirs.len()) return;
  for (int i = 0; i < tokens.len(); i++) {
    String token = tokens[i], name = NULL;
    if (token == "-l" && i + 1 < tokens.len()) name = tokens[++i];
    else if (token.startswith("-l") && token.len() > 2) name = token[2:];
    if (name) _record_library_candidates(h, dirs, name);
  }
}

/* Expands both compiler-driver spellings for passing arguments to ld. */
static Array _linker_tokens(List arguments) {
  Array tokens = [];
  for (List rest = arguments; rest; rest = rest.cdr()) {
    String arg = rest.car();
    if (arg == "-Xlinker") {
      if (rest.cdr()) {
        rest = rest.cdr();
        tokens.push(rest.car());
      }
    }
    else if (arg.startswith("-Wl,"))
      foreach (String part in arg[4:].split(",")) tokens.push(part);
    else tokens.push(arg);
  }
  return tokens;
}

static Array _library_dirs(Array tokens) {
  Array dirs = [];
  for (int i = 0; i < tokens.len(); i++) {
    String token = tokens[i];
    if (token == "-L" && i + 1 < tokens.len())
      dirs.push(Path.absolute(tokens[++i]));
    else if (token.startswith("-L") && token.len() > 2)
      dirs.push(Path.absolute(token[2:]));
  }
  String extra = Env.get("LIBRARY_PATH");
  if (extra)
    foreach (String dir in extra.split(":"))
      if (dir.len()) dirs.push(Path.absolute(dir));
  return dirs;
}

static void _record_library_candidates(Helper &h, Array dirs, String name) {
  List candidates = _library_filenames(name);
  if (!candidates) return;
  foreach (String dir in dirs)
    foreach (String file in candidates) {
      String path = dir == "/" ? %"$dir$file" : %"$dir/$file";
      h.deps[path] = 1;
      if (Path.is_file(path)) return;
    }
}

static List _library_filenames(String name) {
  if (name.startswith(":")) return name.len() > 1 ? $(name[1:]) : NULL;
#ifdef __APPLE__
  return $(%"lib$name.dylib", %"lib$name.a");
#else
  return $(%"lib$name.so", %"lib$name.a");
#endif
}

/* `cc_args` without the flags that select a target architecture, ABI, or
   system root, since the helper runs on the host. */
static List _host_args(List cc_args) {
  Array kept = [];
  for (List rest = cc_args; rest; rest = rest.cdr()) {
    String arg = rest.car();
    if (arg == "-target" || arg == "--target" || arg == "-arch" ||
        arg == "--sysroot" || arg == "-isysroot") {
      if (rest.cdr()) rest = rest.cdr();
    }
    else if (!arg.startswith("--target=") && !arg.startswith("--sysroot=") &&
             !arg.startswith("-m"))
      kept.push(arg);
  }
  return kept;
}

/* The request's native modules and the module of each imported package
   that the compiler does not link. */
static Array _modules(CliRequest request, Map packages) {
  Array modules = request.native_modules.map(
    %!(String path) => Path.absolute(path));
  foreach ((String root, Var _) in packages) {
    String name = Path.basename(root);
    String module = %"$root/builds/$name.module";
    if (!Compiler.links_extension(name) && Path.is_file(module) &&
        !(module in modules)) modules.push(module);
  }
  return modules;
}

/* Everything the helper is built with besides its sources. The helper's
   own source is read at build time, not linked into the compiler, so the
   stamp does not cover it. Native response and archive digests enter the
   identity because a changed archive leaves the group objects unchanged.
   A group parsed without the preprocessor reads no runtime headers, so
   `--no-cpp` builds a helper of its own. */
static String _identify(Helper &h, String stamp, String compiler) {
  String loop = _loop_text();
  String cpp = h.frontend.request.no_cpp ? "no-cpp"
    : h.frontend.request.cpp_expansion ? "expand-cpp" : "source";
  return %"$stamp\n$compiler\n$cpp\n$(_cc_flags().repr())\n"
    + %"$(h.flags.repr())\n$(h.include)\n$(h.toolchain.runtime_lib)\n"
    + %"$(h.modules.list().repr())\n$(h.toolchain.ld_args.repr())\n"
    + %"$(_digests(h.deps).repr())\n"
    + %"$(h.frontend.request.package_dirs.repr())\n"
    + %"$(h.packages.keys().list().sort().repr())\n"
    + (loop ? loop.sha256() : "");
}

/* The build directory is keyed by the identity and the paths of the
   sources. A changed source builds the same directory again, which keeps
   the helper when no group object changes. */
static String _directory(
  String root, String identity, Array owners) {
  Array key = [identity];
  foreach (String path in owners) key.push(path);
  return %"$root/meta/project-$(String.sha256("\n".join(key)))";
}

/* Removes per-parse outputs for `base`, keeping `.d` and `.o` so unchanged
   groups skip recompilation. */
static void _clear(String base) {
  foreach (String suffix in %(".c" ".deps" ".failure")) {
    String file = %"$base$suffix";
    if (Path.exists(file)) Path.remove_file(file);
  }
}

/* Parses the unit at `path` for the group of table `index`, which the
   parse writes into the build directory, adding the files it read to
   `deps`. Diagnostics are the translation's to report. A unit that does
   not parse leaves the part it reached, and the files it read decide when
   it parses again. */
static void _parse(Helper &h, String path, int index) {
  Frontend f = h.frontend;
  with (f.request.package_dirs = f.request.package_dirs) {
    foreach ((String root, Var _) in h.packages)
      f.request.package_dirs = f.request.package_dirs.append(
        $(Path.dirname(root)));
    _parse_source(h, f, path, index);
  }
}

static void _parse_source(
  Helper &h, Frontend f, String path, int index) {
  ParsedUnit unit;
  int started = f.start(path, unit);
  defer unit.close();
  unit.compiler.meta_build = index + 1;
  unit.compiler.diagnostics.limit = 0;
  if (!started) return;
  /* A call of a project function the collection meets fails before the
     helper exists; the parse still reaches every definition. */
  unit.collect(f);
  unit.compiler.diagnostics.reset();
  if (!unit.parse()) {
    List entry = NULL;
    foreach (List diagnostic in unit.compiler.diagnostics())
      if (diagnostic.assoc(<severity>) == <error>) {
        entry = diagnostic;
        break;
      }
    /* After a deferred form, later code can name declarations that only
       its expansion supplies. The translation owns those diagnostics. */
    if (entry && entry.assoc(<code>) != <meta-later>) {
      String failure = Compiler.meta_diagnostic_line(entry);
      Path.write_text(
        %"$(_base(h, index)).failure",
        %"its unit did not translate: $failure");
    }
  }
  foreach ((String read, Var _) in unit.compiler.deps) h.deps[read] = 1;
}

/* One in-flight group C compilation. */
static typedef struct GroupJob { int index; Job job; } GroupJob;

/* Compiles every dirty group (concurrently up to `jobs` when more than one
   is dirty) and records all groups in deterministic `1..N` order. */
static void _compile_groups(Helper &h, int count) {
  Map results = {};
  Array dirty = auto [];
  for (int index = 1; index < count; index++) {
    String base = _base(h, index);
    if (!Path.is_file(%"$base.deps")) continue;
    if (Path.is_file(%"$base.failure")) {
      results[index] = Path.read_text(%"$base.failure");
      continue;
    }
    if (_group_clean(h, index)) {
      _add_depfile(%"$base.d", h.deps);
      continue;
    }
    dirty.push(index);
  }
  int jobs = h.frontend.request.jobs;
  if (jobs > 1 && dirty.len() > 1) _compile_parallel(h, dirty, jobs, results);
  else
    foreach (int index in dirty) {
      String failure = _compile(h, index, h.owners[index - 1]);
      if (failure) results[index] = failure;
    }
  for (int index = 1; index < count; index++) {
    Var failure;
    _record(h, index, results.try_get(index, failure) ? failure : NULL);
  }
}

/* Whether group `index`'s emitted `.c`/`.h` and all `.d` prerequisites match
   the previous manifest so its existing `.o` can be reused. */
static int _group_clean(Helper &h, int index) {
  String base = _base(h, index);
  if (!h.prev_deps.len() || !Path.is_file(%"$base.o") ||
      !Path.is_file(%"$base.d")) return 0;
  Var prev_c, prev_h;
  String cur_c = _digest(%"$base.c"), cur_h = _digest(_header(h, index));
  if (!cur_c || cur_c == "search:absent" ||
      !h.before_c.try_get(index, prev_c) || cur_c != prev_c ||
      !h.before_h.try_get(index, prev_h) || cur_h != prev_h) return 0;
  List deps = translation_depfile_parse(Path.read_text(%"$base.d"));
  if (!deps) return 0;
  foreach (String dependency in deps) {
    String path = Path.absolute(dependency);
    Var recorded;
    if (!h.prev_deps.try_get(path, recorded) || _digest(path) != recorded)
      return 0;
  }
  return 1;
}

static List _compile_command(Helper &h, int index, String unit) {
  String base = _base(h, index);
  Toolchain t = h.toolchain;
  return $(
    t.cc, @(_cc_flags()), "-iquote", h.directory, "-iquote",
    Path.dirname(unit), "-iquote", h.include, @(h.flags), "-MD", "-MF",
    %"$base.d", "-c", %"$base.c", "-o", %"$base.o");
}

/* Compiles dirty group `index` serially. Removing any stale `.d` before
   running `cc` ensures a missing-header failure marks `h.uncovered`. */
static String _compile(Helper &h, int index, String unit) {
  String depfile = %"$(_base(h, index)).d";
  if (Path.exists(depfile)) Path.remove_file(depfile);
  String failure = Compiler.meta_cc_run(
    _compile_command(h, index, unit), h.directory);
  return _finish_compile(h, index, failure);
}

/* Compiles dirty groups concurrently up to `jobs` using `Job.wait_any`. */
static void _compile_parallel(
  Helper &h, Array dirty, int jobs, Map results) {
  Array active = auto [];
  GroupJob *slots = xcalloc(jobs, sizeof(GroupJob));
  defer {
    foreach (Job job in active) job.cleanup();
    xfree(slots);
  }
  int next = 0, live = 0;
  while (next < dirty.len() || live) {
    while (next < dirty.len() && live < jobs) {
      int index = dirty[next++];
      String failure = NULL;
      Job job = _start_compile(h, index, h.owners[index - 1], failure);
      if (!job) {
        results[index] = _finish_compile(h, index, failure);
        continue;
      }
      slots[live++] = (GroupJob) {.index = index, .job = job};
      active.push(job);
    }
    if (!live) break;
    Job finished = Job.wait_any(active);
    int slot = _find_slot(slots, live, finished);
    int index = slots[slot].index;
    slots[slot] = slots[--live];
    String failure = finished.status()
      ? Compiler.meta_cc_failure(finished.errors_text, h.directory) : NULL;
    failure = _finish_compile(h, index, failure);
    if (failure) results[index] = failure;
  }
}

static Job _start_compile(
  Helper &h, int index, String unit, String &failure) {
  String depfile = %"$(_base(h, index)).d";
  if (Path.exists(depfile)) Path.remove_file(depfile);
  List command = _compile_command(h, index, unit);
  Job job = command.job().options(stdout: <capture>, stderr: <capture>);
  try return job.start();
  catch %((!or not-found io-fail) *detail): {
    long error = detail.assoc(<"errno">);
    String reason = %"x2c: error: cannot run '$(command.car())': $(
      String.new(strerror((int) error)))";
    failure = Compiler.meta_cc_failure(reason, h.directory);
    return NULL;
  }
}

static int _find_slot(GroupJob *slots, int count, Job target) {
  for (int i = 0; i < count; i++)
    if (slots[i].job == target) return i;
  return 0;
}

static String _finish_compile(Helper &h, int index, String failure) {
  String depfile = %"$(_base(h, index)).d";
  if (failure && !Path.is_file(depfile)) h.uncovered = 1;
  _add_depfile(depfile, h.deps);
  return failure;
}

/* Adds each dependency of the depfile at `path` to `deps`. */
static void _add_depfile(String path, Map deps) {
  if (!Path.is_file(path)) return;
  foreach (String dependency in
           translation_depfile_parse(Path.read_text(path)))
    deps[Path.absolute(dependency)] = 1;
}

/* A table whose parse left a group joins the groups, with why it does not
   build or with its object. An object that differs from the earlier
   build's changes the helper. */
static void _record(Helper &h, int index, String failure) {
  String base = _base(h, index);
  if (!Path.is_file(%"$base.deps")) return;
  h.groups.push(index);
  if (failure) h.failures.push($(index, failure));
  else {
    h.built.push(index);
    h.objects.push(%"$base.o");
    if (_digest(%"$base.o") != h.before[index]) h.changed = 1;
  }
}

/* The path of table `index`'s group files, without their suffixes. */
static String _base(Helper &h, int index) =>
  %"$(h.directory)/group-$index";

static String _header(Helper &h, int index) =>
  %"$(h.directory)/meta_group_$index.h";

// linking

/* Links the helper with the runtime when an object or the table changed,
   so a change to program code alone keeps the helper. A loop that does not
   build is a fault of the installation, such as a missing driver, which no
   digest records. Returns why the helper does not link, or NULL. */
static String _link(Helper &h, int count) {
  String failure = NULL;
  String support = _support(h, failure);
  if (!support) {
    h.uncovered = 1;
    return failure;
  }
  String tables = %"$(h.directory)/tables.c", table = _tables(h.built, count);
  String helper = %"$(h.directory)/helper";
  if (!h.changed && Path.is_file(tables) && Path.read_text(tables) == table &&
      Path.is_file(helper)) return NULL;
  Path.write_text(tables, table);
  String output = _temporary(helper);
  failure = Compiler.meta_cc_run(
    _link_arguments(h, output, tables, support), NULL);
  if (!failure) Path.move_to(output, helper);
  else if (Path.exists(helper)) Path.remove_file(helper);
  return failure ? _link_failure(h, failure) : NULL;
}

/* A group that did not compile leaves the symbols the other groups call
   undefined, so a link failure names those groups' failures first. */
static String _link_failure(Helper &h, String failure) {
  Array reasons = [];
  foreach (List row in h.failures) reasons.push(row.cadr());
  reasons.push(%"the helper did not link: $failure");
  return "; ".join(reasons.list_free());
}

/* The object of the helper's protocol loop, which this compiler translates
   once per identity, or NULL with `failure` set. */
static String _support(Helper &h, String &failure) {
  String text = _loop_text();
  if (!text) {
    failure = "cannot read the helper's loop sources";
    return NULL;
  }
  String key = String.sha256(%"$(h.identity)\n$(text.sha256())");
  String directory = %"$(Compiler.cache_root())/meta/support-$key";
  String object = %"$directory/meta-helper.o";
  if (Path.is_file(object)) return object;
  Path.make_dirs(directory);
  int lock = Path.lock_file(%"$directory/lock", 1);
  defer close(lock);
  if (Path.is_file(object)) return object;
  failure = _compile_support(h, text, directory, object);
  return failure ? NULL : object;
}

/* The text of that unit, or NULL when a source is missing. */
static String _loop_text(void) {
  String text = "";
  foreach (String path in _loop_sources()) {
    if (!Path.is_file(path)) return NULL;
    text += Path.read_text(path);
  }
  return text;
}

/* Every helper links one unit that answers the compiler's calls: its
   protocol loop and the compiler queries generated from `lib/meta.x`. */
static List _loop_sources(void) => $(
  %"$(x2c_get_root())/etc/meta-helper.x",
  %"$(x2c_get_root())/etc/meta-queries.x");

/* Translates the loop's `text` into `directory` and compiles it to
   `object`. Returns why not, or NULL. */
static String _compile_support(
  Helper &h, String text, String directory, String object) {
  String source = %"$directory/meta-helper.x";
  Path.write_text(source, text);
  String driver = Compiler.driver_executable();
  if (!driver) return "the matching x2c compiler is unavailable";
  String printed = NULL, errors = NULL;
  if (tool_capture(
    %($driver "translate" "--out-dir" $directory $source),
    printed, errors))
    return %"cannot translate $source: $(errors.strip())";
  Toolchain t = h.toolchain;
  String include = h.include, output = _temporary(object);
  String failure = Compiler.meta_cc_run(
    $(
      t.cc, @(_cc_flags()), "-iquote", directory, "-iquote", include, "-c",
      %"$directory/meta-helper.c", "-o", output), NULL);
  if (!failure) Path.move_to(output, object);
  return failure;
}

/* The path a process writes before it moves the result to `path`. */
static String _temporary(String path) =>
  %"$path.$("%ld".printf((long) getpid()))";

/* The unit that gives the helper each built table by index. */
static String _tables(Array built, int count) {
  Buffer out = Buffer.new();
  out.write("#include \"x2c.h\"\n");
  foreach (int index in built)
    out.printf("Map x2c_module_targets_%d(void);\n", index);
  out.write(
    $dedent(%"
    Map x2c_meta_helper_table(int index) {
      switch (index) {
  "));
  foreach (int index in built)
    out.printf("    case %d: return x2c_module_targets_%d();\n", index, index);
  out.write("  }\n  return NULL;\n}\n");
  out.printf("int x2c_meta_helper_count(void) { return %d; }\n", count);
  return out;
}

/* Native modules and extension archives use their host's runtime, including
   units the helper itself never calls, so those links force-load the whole
   runtime archive. Ordinary helpers link only referenced runtime members. */
static List _link_arguments(
  Helper &h, String output, String tables, String support) {
  Toolchain t = h.toolchain;
  String archive = Compiler.extension_archive();
  if (h.modules.len() > 0 || archive) {
#ifdef __APPLE__
    t.ld_args = t.ld_args.append($(%"-Wl,-force_load,$(t.runtime_lib)"));
#else
    t.ld_args = t.ld_args.append(
      %("-Wl,--export-dynamic,--whole-archive" $(t.runtime_lib)
        "-Wl,--no-whole-archive"));
#endif
  }
  List inputs = $(@(h.objects.list()), tables, support);
  if (archive) inputs = inputs.append($(archive));
  ToolAction link = t.link_action(output, inputs);
  return $(@(link.arguments), @(_cc_flags()), "-iquote", h.include);
}

/* The C compiler flags of meta code, besides its include directories. */
static List _cc_flags(void) => %("-fsigned-char" "-O1");

// manifests

/* Writes the manifest into the build directory and returns it:
   `(groups (K ...))` for each table that has a group, `(failures ((K WHY)
   ...))` for those that do not build, `(failure WHY)`, empty unless the
   helper does not link, `(deps ((PATH DIGEST) ...))` for every file the
   build read, and `(covered 1)` when those digests decide the outcome. */
static List _write_manifest(Helper &h, String failure) {
  List manifest = %(
    (groups $(h.groups.list())) (failures $(h.failures.list()))
    (failure $(failure ? failure : "")) (deps $(_digests(h.deps)))
    (covered $(!h.uncovered)));
  Buffer out = auto Buffer.new();
  out.write_datum(manifest, 0);
  Path.write_buffer(%"$(h.directory)/manifest", out);
  return manifest;
}

/* Each file of `paths` that can be read, with its digest, in order. */
static List _digests(Map paths) {
  Array rows = [];
  foreach ((String path, int _) in paths) {
    String digest = _digest(path);
    if (digest) rows.push($(path, digest));
  }
  return rows.sort();
}

/* Parses the manifest in `directory`, or returns NULL when absent or bad. */
static List _read_manifest(String directory) {
  String path = %"$directory/manifest";
  if (!Path.is_file(path)) return NULL;
  String text = Path.read_text(path);
  unsigned cursor = 0;
  Var datum = void;
  try text.read_datum(cursor, datum);
  catch %((!or incomplete malformed) *): return NULL;
  return datum is <list> ? datum : NULL;
}

/* The dependency map recorded in `directory`'s previous manifest, or empty. */
static Map _manifest_deps(String directory) {
  Map deps = {};
  List manifest = _read_manifest(directory);
  if (!manifest) return deps;
  foreach (List row in manifest.assoc(<deps>)) {
    (String file, String digest) = row;
    deps[file] = digest;
  }
  return deps;
}

/* The manifest a previous build left in `directory` when every file it
   read is unchanged and those files decide its outcome, or NULL. An
   unchanged failing build fails the same way, so its manifest is reused. */
static List _current(String directory) {
  List manifest = _read_manifest(directory);
  if (!manifest || !manifest.assoc(<covered>)) return NULL;
  foreach (List row in manifest.assoc(<deps>)) {
    (String file, String digest) = row;
    if (_digest(file) != digest) return NULL;
  }
  return manifest;
}

/* Hash readable contents and resolved identity; an absent candidate has a
   stable fact too, so adding it invalidates a cached helper. */
static String _digest(String path) {
  if (path.startswith("cwd:")) path = path[4:];
  if (!SourceView.exists(NULL, path)) return "search:absent";
  auto File input = fopen(path, "rb");
  if (!input) return NULL;
  return %"$(Path.absolute(path)):$(input.sha256())";
}
