/*  cache.x -- source collection cache

    Copyright (c) 2026 Gary William Flake.
*/

// the process cache

/* Process cache: canonical path ->
   `(ordered-parts hash definitions dependencies include-roots)`.
   A part is a declaration Map or an included source path. Dependencies
   map macro and embedded-text paths to a content hash or 1. CPP directives
   share the ordered parts with declarations and include paths. Entries
   outlive per-unit scopes, so every retained key and value belongs to
   process_cache_scope. */
static Map process_cache = NULL;

// cache lifecycle

/** Makes the next collection recheck source files and interfaces after an
    interactive edit. Drops cache indexes, retaining their backing rows:
    already-open units may still use those declarations.
*/
void Compiler.refresh_source_collections(void) {
  _reset_cache(process_cache);
  _reset_cache(provisional_entries);
  _reset_cache(cold_providers);
  _reset_cache(declared_functions);
  _reset_cache(source_hashes);
  _reset_cache(linked_providers);
}

/** Drops the entries a meta build collected without declaration defaults
    or with placeholders for its meta calls. Call after the meta build's
    parses.
*/
void Compiler.forget_provisional_entries(void) {
  if (!provisional_entries) return;
  foreach (String path in provisional_entries.keys())
    (void) _process_cache().del(path);
  provisional_entries = NULL;
}

// source collection cache

static void _reset_cache(Map &cache) {
  if (!cache) return;
  cache.cleanup();
  cache = _cache_map();
}

module Map _cache_map(void) {
  auto (&process_cache_scope) return {};
}

module Map _process_cache(void) {
  if (process_cache != NULL) return process_cache;
  auto (&process_cache_scope) {
    Scope.shutdown_hook(_cache_shutdown);
    process_cache = {};
    source_hashes = {};
    linked_providers = {};
  }
  return process_cache;
}

static void _cache_shutdown(void) {
  process_cache_scope.destroy();
  process_cache_scope = NULL;
  process_cache = NULL;
  provisional_entries = NULL;
  cold_providers = NULL;
  declared_functions = NULL;
  linked_records = NULL;
  source_hashes = NULL;
  linked_providers = NULL;
}

module Map _cache_copy(Map map) {
  auto (&process_cache_scope) return map.copy();
}

/* Native declaration calls can change provider state. Only their cold walk
   reproduces both the signatures and effects in the provider's own session. */
module List _collection_entry(Compiler c, String path) {
  List entry = _entry(c, path);
  if (!entry || path in c.collection_native_files) return entry;
  foreach (Var part in entry.car())
    if (part is <map> && %("collection-native") in part.map()) {
      _process_cache().del(path);
      return NULL;
    }
  return entry;
}

/* A file's entry: collected in this process, or read from its interface. */
module List _entry(Compiler c, String canonical) {
  Var cached = _process_cache()[canonical];
  if (cached is <list>) {
    if (List.equal(cached.list()[4], _interface_include_dirs(c, canonical)))
      return cached;
    (void) _process_cache().del(canonical);
  }
  return _interface_read(c, canonical);
}

/** The hash a compiler stores for source text. It is not `String.hash`,
    because the next compiler must compute the value that this one wrote.
*/
String Compiler.content_hash(String text) => "%08x".printf(
  text ? x2c_hash_bytes(0, text, (size_t) text.len()) : 0);

module void _cache_dependencies(Map dependencies, Map additions) {
  foreach ((String path, Var hash) in additions)
    _cache_dependency(dependencies, path, hash);
}

module void _cache_dependency(Map dependencies, String path, Var hash) {
  _retain(path);
  _retain(hash);
  dependencies.merge_translation_dependency(path, hash);
}

/* Unresolvable paths retain the caller's spelling. This is
   `Compiler.canonical_path` without a source view: an unsaved file keeps
   the spelling the include search built, which keys its process-cache
   entry, and `SourceView.resolve_include` searches with no Compiler. */
module String _canonical_path(String path) {
  String real = Path.real(path);
  return real ? real : path;
}

module String _canonical_lib(void) {
  static char cache[PATH_MAX];
  return _root_directory(cache, "lib");
}

module String _canonical_include(void) {
  static char cache[PATH_MAX];
  return _root_directory(cache, "include/x2c");
}

module String _canonical_src(void) {
  static char cache[PATH_MAX];
  return _root_directory(cache, "src");
}

module String _canonical_cwd(void) {
  static char cache[PATH_MAX];
  return _cached_canonical(cache, ".");
}

/* Canonical process-wide include roots. */
static String _cached_canonical(char *cache, String dir) {
  if (!*cache && !realpath(dir, cache))
    snprintf(cache, PATH_MAX, "%s", (char *) dir);
  return cache;
}

/* The root's `dir`, spelled only until `cache` holds it. */
static String _root_directory(char *cache, String dir) =>
  *cache ? cache : _cached_canonical(cache, %"$(x2c_get_root())/$dir");

module void _retain_rows(List parts) {
  foreach (Var part in parts) {
    if (part is not <map>) continue;
    foreach (Var (key, value) in part.map()) {
      _retain(key);
      _retain(value);
    }
  }
}

/* A value the cache keeps must be owned beyond every unit's pools. */
module void _retain(Var value) {
  if (value is <list>) _require_retained(value.list().try_own());
  /* The tag test establishes the String payload kept by the cache. */
  if (value is <string>) _require_retained(value.string_payload().try_own());
}

module void _require_retained(int owned) {
  if (owned) return;
  x2c_fatal("x2c: could not retain process cache entry");
}
