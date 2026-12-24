/*  main.x -- inspect and prune the per-user compiler cache

    Copyright (c) 2026 Gary William Flake.
*/
#include "utils.x"
#include "args.x"
#include "path.x"
#include <dirent.h>
#include <fcntl.h>
#include <limits.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

String x2c_embedded_identity(void);

static typedef struct stat CacheStat;

static typedef enum Family {
  PROJECT, SUPPORT, META_OTHER, SCRIPTS, RUNS, REPL, RUNTIME_MODULES,
  PYTHON, COSMOPOLITAN, TOOLS, OTHER, FAMILY_COUNT
} Family;

static const char *family_names[] = {
  "meta/project", "meta/support", "meta/other", "scripts", "runs", "repl",
  "runtime-modules", "python", "cosmopolitan", "tools", "other"
};

static typedef struct Usage {
  unsigned long long bytes, entries;
  time_t modified;
} Usage;

static typedef struct Cache {
  Path root;
  Usage usage[FAMILY_COUNT];
  time_t cutoff;
  int prune, apply, list;
  Family family;
  Array selected;
} Cache;

int main(int argc, char **argv) {
  x2c_initialize_command_environment(argv[0], x2c_embedded_identity());
  List words = Args.from_argv(argc, argv);
  String verb = words.car();
  if (!verb || verb == "-h" || verb == "--help") return _help();
  Cache c = { .root = Compiler.cache_root(), .family = FAMILY_COUNT };
  if (verb == "prune") c.prune = 1;
  else if (verb != "status") Diagnostics.driver_error(%"cache: unknown $verb");
  List spec = c.prune ? %(
    (-h --help (help "Show command help"))
    (--older-than (value Nd) (help "Select entries older than N days"))
    (--kind (value kind) (help "Select project or support (default: both)"))
    (--list (help "Print the relative paths of selected entries"))
    (--apply (help "Remove entries after users of this cache have exited")))
    : %((-h --help (help "Show command help")));
  Map options = auto _options(words.cdr(), spec);
  if (options["help"]) {
    puts(Args.usage(%"x2c cache $verb", spec));
    return 0;
  }
  if (c.prune) _set_prune_options(c, options);
  Path root = c.root;
  if (!root || !root[0])
    Diagnostics.driver_error("cache: set X2C_CACHE_DIR to a cache directory");
  Array selected = auto c.selected;
  try {
    _scan(c);
    _print(c);
  }
  catch %((!or not-found io-fail) *detail): Diagnostics.host_error(detail);
  return 0;
}

// options

static int _help(void) {
  puts($dedent(%"
    Usage:
      x2c cache status
      x2c cache prune --older-than Nd [--kind project|support] [--list]
                      [--apply]

    Show allocated cache bytes by family, or preview an age-based prune.
    Prune considers whole entry directories under meta/project-* and
    meta/support-*. A preview is read-only. Use --apply only after all
    processes using the cache have exited.
  "));
  return 0;
}

static Map _options(List words, List spec) {
  try return Args.parse(words, spec);
  catch %(bad-arg (operation "Args.parse") (reason ?why) *):
    Diagnostics.driver_error(%"cache: $why");
  return NULL;
}

static void _set_prune_options(Cache &c, Map options) {
  String age = options["older-than"], kind = options["kind"];
  if (!age)
    Diagnostics.driver_error("cache prune: --older-than Nd is required");
  c.cutoff = _cutoff(age);
  if (kind == "project") c.family = PROJECT;
  else if (kind == "support") c.family = SUPPORT;
  else if (kind)
    Diagnostics.driver_error("cache prune: expected project or support");
  c.apply = options["apply"].integer();
  c.list = options["list"].integer();
  if (c.apply) c.selected = [];
}

static time_t _cutoff(String age) {
  const char *text = age;
  char *end = NULL;
  errno = 0;
  long long days = strtoll(text, &end, 10);
  if (errno == ERANGE || *text < '0' || *text > '9' || days < 1 ||
      days > LLONG_MAX / 86400 || strcmp(end, "d"))
    Diagnostics.driver_error("cache prune: expected --older-than <days>d");
  return time(NULL) - days * 86400;
}

// inventory

static void _scan(Cache &c) {
  DIR *root = _open_dir(AT_FDCWD, c.root);
  if (!root) return;
  defer closedir(root);
  int fd = dirfd(root);
  if (c.prune) {
    _scan_family(c, fd, "meta", META_OTHER);
    return;
  }
  for (struct dirent *entry = _next(root); entry; entry = _next(root)) {
    const char *name = entry->d_name;
    CacheStat info;
    if (!_stat_at(fd, name, info)) continue;
    Family family = _root_family(name);
    if (S_ISDIR(info.st_mode)) _scan_family(c, fd, name, family);
    else {
      c.usage[family].entries++;
      c.usage[family].bytes += _blocks(info);
    }
  }
}

static void _scan_family(
  Cache &c, int parent, const char *name, Family family) {
  DIR *directory = _open_dir(parent, name);
  if (!directory) return;
  defer closedir(directory);
  int fd = dirfd(directory);
  CacheStat info;
  if (fstat(fd, &info)) File.path_error("cache scan", name, errno);
  if (!c.prune) c.usage[family].bytes += _blocks(info);
  Array selected = c.selected;
  struct dirent *entry;
  while ((entry = _next(directory))) {
    const char *child = entry->d_name;
    CacheStat item;
    if (!_stat_at(fd, child, item)) continue;
    Family kind = family == META_OTHER ? _meta_family(child, item) : family;
    if (c.prune && !_eligible(c, kind, item)) continue;
    Usage use = { .modified = item.st_mtime };
    _measure(use, fd, child, item, info.st_dev);
    if (c.prune && use.modified >= c.cutoff) continue;
    c.usage[kind].entries++;
    c.usage[kind].bytes += use.bytes;
    if (c.prune && c.list) printf("meta/%s\n", child);
    if (c.apply)
      selected.push($(String.new(child), (long) item.st_ino,
                      (long) item.st_mtime));
  }
  if (c.apply) _remove_selected(c, fd, info);
}

static void _measure(
  Usage &u, int parent, const char *name, CacheStat &info, dev_t device) {
  if (info.st_dev != device) File.path_error("cache scan", name, EXDEV);
  u.bytes += _blocks(info);
  if (info.st_mtime > u.modified) u.modified = info.st_mtime;
  if (!S_ISDIR(info.st_mode)) return;
  DIR *directory = _open_dir(parent, name);
  if (!directory) return;
  defer closedir(directory);
  int fd = dirfd(directory);
  struct dirent *entry;
  while ((entry = _next(directory))) {
    CacheStat child;
    if (_stat_at(fd, entry->d_name, child))
      _measure(u, fd, entry->d_name, child, device);
  }
}

static Family _root_family(const char *name) {
  if (!strcmp(name, "meta")) return META_OTHER;
  for (int i = SCRIPTS; i < OTHER; i++)
    if (!strcmp(name, family_names[i])) return (Family) i;
  return OTHER;
}

static Family _meta_family(const char *name, CacheStat &info) {
  if (!S_ISDIR(info.st_mode)) return META_OTHER;
  if (!strncmp(name, "project-", 8) && _hash_name(name + 8)) return PROJECT;
  if (!strncmp(name, "support-", 8) && _hash_name(name + 8)) return SUPPORT;
  return META_OTHER;
}

static int _hash_name(const char *name) {
  size_t hex = strspn(name, "0123456789abcdef");
  return hex == 64 && !name[hex];
}

static int _eligible(Cache &c, Family family, CacheStat &info) {
  return family <= SUPPORT && (c.family == FAMILY_COUNT || c.family == family)
    && info.st_mtime < c.cutoff;
}

static unsigned long long _blocks(CacheStat &info) =>
  (unsigned long long) info.st_blocks * 512;

static DIR *_open_dir(int parent, const char *name) {
  int fd = openat(
    parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  if (fd < 0 && errno == ENOENT) return NULL;
  if (fd < 0) File.path_error("cache scan", name, errno);
  DIR *directory = fdopendir(fd);
  if (!directory) {
    int error = errno;
    close(fd);
    File.path_error("cache scan", name, error);
  }
  return directory;
}

static struct dirent *_next(DIR *directory) {
  while (1) {
    errno = 0;
    struct dirent *entry = readdir(directory);
    if (!entry && errno) File.path_error("cache scan", NULL, errno);
    if (!entry || (strcmp(entry->d_name, ".") && strcmp(entry->d_name, "..")))
      return entry;
  }
}

static int _stat_at(int fd, const char *name, CacheStat &info) {
  if (!fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW)) return 1;
  if (errno != ENOENT) File.path_error("cache scan", name, errno);
  return 0;
}

// apply and report

/* Finish reading the directory before removing entries from it. */
static void _remove_selected(Cache &c, int fd, CacheStat &meta) {
  Array selected = c.selected;
  if (!selected.len()) return;
  Path path = Path.join(c.root, "meta");
  CacheStat current;
  if (lstat(path, &current)) File.path_error("cache prune", path, errno);
  if (current.st_dev != meta.st_dev || current.st_ino != meta.st_ino)
    File.path_error("cache prune", path, ESTALE);
  Path staging = _staging_directory(path);
  defer rmdir(staging);
  foreach (List candidate in selected) {
    (String name, long inode, long modified) = candidate;
    Context entry = auto Context.open_isolated();
    Path target = path.join(name);
    CacheStat info;
    if (!_stat_at(fd, name, info) || (long) info.st_ino != inode ||
        (long) info.st_mtime != modified)
      File.path_error("cache prune", target, ESTALE);
    /* Detach the entry before any removal can leave it incomplete. */
    Path detached = staging.join(name);
    if (renameat(fd, name, AT_FDCWD, detached))
      File.path_error("cache prune", target, errno);
    detached.remove_tree();
  }
}

static Path _staging_directory(Path meta) {
  String pattern = meta.join(".prune-XXXXXX");
  char *path = xmemdup(pattern, pattern.len() + 1);
  if (!mkdtemp(path)) File.path_error("cache prune", meta, errno);
  return String.new(path);
}

static void _print(Cache &c) {
  printf("Cache root: %s\n", c.root);
  if (c.prune) puts(c.apply ? "Pruned entries" : "Preview: entries to remove");
  printf("%-18s %10s %16s %10s\n", "Family", "Entries", "Allocated bytes",
         "GiB");
  Usage total = {};
  for (int i = 0; i < FAMILY_COUNT; i++) {
    if (c.prune &&
        (i > SUPPORT || (c.family != FAMILY_COUNT && c.family != i)))
      continue;
    Usage use = c.usage[i];
    if (!c.prune && !use.entries && !use.bytes) continue;
    _print_row(family_names[i], use);
    total.bytes += use.bytes;
    total.entries += use.entries;
  }
  _print_row("Total", total);
}

static void _print_row(const char *name, Usage use) {
  printf("%-18s %10llu %16llu %10.3f\n", name, use.entries, use.bytes,
         use.bytes / 1073741824.0);
}
