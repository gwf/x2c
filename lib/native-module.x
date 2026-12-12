/*  native-module.x -- native functions loaded into an exported x2c runtime

    Copyright (c) 2026 Gary William Flake.
*/

#pragma once
#include "x2c.x"
#include "path.x"
#include "process.x"
#include "digest.x"
#include <errno.h>
#include <limits.h>
#include <string.h>
#include <unistd.h>
#if !defined(__EMSCRIPTEN__) && !defined(_WIN32) && !defined(__CYGWIN__)
#include <dlfcn.h>
#endif
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

/** A view of a loaded image's public functions. The running process keeps
    every loaded image so a retained Func can continue calling its code. */
typedef struct NativeModule { Map targets; } *NativeModule;
/** Returns an image's public name-to-function table in the caller's Scope. */
typedef Map (*X2CModuleEntry)(void);

static Scope image_scope;
static pthread_mutex_t image_mutex =
  (pthread_mutex_t) PTHREAD_MUTEX_INITIALIZER;

/** Loads a module built by the host's compiler. Descriptor registration
    must finish before the first Thread starts. Missing runtime exports or
    a compiler mismatch raise bad-state before opening the image. */
NativeModule NativeModule.load(Path path) {
  String expected = _host_stamp();
  int descriptors = 0;
  if (!path || x2c_image_stamp(path, expected, descriptors) != 1)
    raise %(bad-state (operation "NativeModule.load")
                      (reason "module stamp mismatch") (path $path));
  Path absolute = path.absolute();
  String failure = NULL;
  Scope storage = NULL;
  defer _retain(storage);
  X2CModuleEntry entry;
  {
    if (descriptors) x2c_descriptor_thread_start_begin();
    defer { if (descriptors) x2c_descriptor_thread_start_end(0); }
    if (descriptors && x2c_descriptor_registration_frozen())
      raise %(bad-state (operation "NativeModule.load")
                        (reason "descriptor registration is frozen"));
    auto (&storage) entry = x2c_image_entry(absolute, failure);
  }
  if (!entry) {
    if (!failure) failure = "missing x2c_module_targets";
    raise %(io-fail (operation "NativeModule.load") (path $path)
                    (reason $failure));
  }
  NativeModule module = Scope.malloc(sizeof(struct NativeModule));
  module.targets = entry();
  return module;
}

/** Loads the module, compiling its source on a cache miss. If the source
    changes, the compiler builds a new image. Existing Func values continue to
    call the earlier image.
*/
NativeModule NativeModule.build(Path source) {
  String stamp = _host_stamp();
  if (!source) raise %(bad-arg (operation "NativeModule.build"));
  Path input = source.absolute(), host = x2c_get_executable();
  if (!host)
    raise %(bad-state (operation "NativeModule.build")
                      (reason "cannot locate the host executable"));
  for (;;) {
    String digest = input.read_text().sha256();
    String key = %($stamp $host $input $digest).repr();
    Path directory = _cache().join(key.sha256());
    Path output = directory.join("module.so");
    if (output.is_file() || _compile(input, digest, host, directory, output))
      return NativeModule.load(output);
  }
}

/* Retry a changed input. Concurrent builders publish one complete image. */
static int _compile(
  Path input, String digest, Path host, Path directory, Path output) {
  directory.make_dirs();
  String pattern = directory.join("build-XXXXXX");
  char *temporary = xmemdup(pattern, pattern.len() + 1);
  defer xfree(temporary);
  if (!mkdtemp(temporary))
    File.path_error("NativeModule.build", directory, errno);
  Path staging = String.new(temporary);
  defer staging.remove_tree();
  Path image = staging.join("module.so");
  Job job = $(_driver(), "build", "--kind", "module", "--loader",
              host, "-o", image, input).job().options(stderr: <capture>);
  int status = job.status();
  if (input.read_text().sha256() != digest) return 0;
  if (status)
    raise %(io-fail (operation "NativeModule.build") (path $input)
                    (reason $(job.errors())));
  if (link(image, output) && errno != EEXIST)
    File.path_error("NativeModule.build", output, errno);
  return 1;
}

/** Returns the named function, or NULL when the image exports no such name. */
Func NativeModule.getindex(NativeModule n, String name) {
  Var value;
  return n && n.targets.try_get(name, value) ? (Func) value : NULL;
}

/** Lists the public names this image exports. */
List NativeModule.names(NativeModule n) {
  List names = NULL;
  if (n) foreach (String key in n.targets.keys()) names = cons(key, names);
  return names;
}

$region.effect(NativeModule.load, %(summary 1 ()));
$region.effect(NativeModule.build, %(summary 1 ()));
$region.effect(NativeModule.names, %(summary 2 ()));
$region.effect(NativeModule.getindex, %(summary 0 (((element 0) return))));

/* A repeated dlopen runs no constructors and needs no storage. */
static void _retain(Scope storage) {
  if (!storage) return;
  pthread_mutex_lock(&image_mutex);
  defer pthread_mutex_unlock(&image_mutex);
  if (!image_scope) {
    image_scope = Scope.new_named("native module images");
    Scope.shutdown_hook(_image_shutdown);
  }
  storage.transfer(image_scope);
}

static void _image_shutdown(void) {
  image_scope.destroy();
  image_scope = NULL;
}

static Path _cache(void) {
  Path cache = Env.get("X2C_CACHE_DIR");
  if (!cache) {
    cache = Env.get("XDG_CACHE_HOME");
    if (!cache) cache = Path.join(Env.get("HOME"), ".cache");
    cache = cache.join("x2c");
  }
  return cache.join("runtime-modules");
}

static Path _driver(void) {
  Path home = Env.get("X2C_HOME");
  if (home) return home.join("bin/x2c");
  const char *built_with = _host_symbol("x2c_runtime_host_compiler");
  if (built_with && !access(built_with, X_OK)) return String.new(built_with);
  return "x2c";
}

static String _host_stamp(void) {
  const char *identity = _host_symbol("x2c_runtime_host_identity");
  if (!identity)
    raise %(bad-state (operation "NativeModule")
                      (reason "build the host with --export-runtime"));
  return %"x2c-module-stamp:$(String.new(identity))";
}

static void *_host_symbol(const char *name) {
#if defined(__EMSCRIPTEN__) || defined(_WIN32) || defined(__CYGWIN__)
  (void) name;
  return NULL;
#elif defined(__APPLE__)
  /* The identity is linked into the image that holds this runtime, which a
     foreign host may have loaded privately. */
  return dlsym(RTLD_SELF, name);
#else
  return dlsym(RTLD_DEFAULT, name);
#endif
}

/** Returns the path of the running process image, or NULL when unavailable. */
String x2c_get_executable(void) {
  char path[PATH_MAX];
#ifdef __APPLE__
  uint32_t length = sizeof(path);
  if (!_NSGetExecutablePath(path, &length))
    return Path.absolute(String.new(path));
#else
  ssize_t length = readlink("/proc/self/exe", path, sizeof(path) - 1);
  if (length >= 0) { path[length] = 0; return String.new(path); }
#endif
  return NULL;
}

/** Checks the image bytes before dlopen can run a constructor. Returns one
    for the expected stamp, zero for a mismatch and -1 for no stamp. */
int x2c_image_stamp(String path, String expected, int &descriptors) {
  descriptors = 0;
  File input = auto fopen(path, "rb");
  if (!input) File.path_error("x2c_image_stamp", path, errno);
  if (fseek(input, 0, SEEK_END))
    File.path_error("x2c_image_stamp", path, errno);
  long end = ftell(input);
  if (end < 0) File.path_error("x2c_image_stamp", path, errno);
  rewind(input);
  char *data = xmalloc(end ? (size_t) end : 1);
  defer xfree(data);
  size_t size = fread(data, 1, end, input);
  if (ferror(input)) File.path_error("x2c_image_stamp", path, errno);
  const char *marker = "x2c-module-stamp:", *flags = "x2c-module-descriptors:1";
  int stamps = 0, current = 0;
  for (size_t i = 0; i + strlen(marker) <= size; i++) {
    if (!memcmp(data + i, marker, strlen(marker))) {
      stamps++;
      current = i + expected.len() < size && !data[i + expected.len()] &&
                !memcmp(data + i, expected, expected.len());
    }
    if (i + strlen(flags) < size &&
        !memcmp(data + i, flags, strlen(flags) + 1))
      descriptors = 1;
  }
  return !stamps ? -1 : stamps == 1 && current;
}

/** Opens a prechecked module locally and retains its image for the process.
    A missing target entry returns NULL. A link failure also sets failure. */
X2CModuleEntry x2c_image_entry(String path, String &failure) {
#if defined(__EMSCRIPTEN__) || defined(_WIN32) || defined(__CYGWIN__)
  failure = "native modules are unavailable on this platform";
  return NULL;
#else
  return _open_posix_image(path, failure);
#endif
}

#if !defined(__EMSCRIPTEN__) && !defined(_WIN32) && !defined(__CYGWIN__)
static X2CModuleEntry _open_posix_image(String path, String &failure) {
  /* Literal tables in the image outlive an isolated loading Context. */
  Pool prior = x2c_pool_exchange(Pool.root());
  defer x2c_pool_exchange(prior);
  void *image = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (!image) { failure = String.new(dlerror()); return NULL; }
  return (X2CModuleEntry) dlsym(image, "x2c_module_targets");
}
#endif
