/*  path.x -- filesystem locations and the operations on them

    Copyright (c) 2026 Gary William Flake.

    A `Path` is a `String` that names a filesystem location; its methods read
    and change the files it names. A failure raises `<not-found>` when a
    named path does not exist and `<io-fail>` for any other host failure,
    both with `operation`, `path`, and `errno` details. Removing a path that
    is already absent succeeds.

    The path-part methods only examine text. `dirname` and `basename` follow
    POSIX, ignoring trailing slashes. Glob patterns use `*` and `?` within
    one path component, `[...]` character classes, `**` for any number of
    components, and backslash to quote the next character. As in a shell, a
    wildcard does not match a leading dot; spell the dot to match it.
*/

#pragma once
#include "x2c.x"

/** A `String` that names a filesystem location. A literal or a `String`
    converts to a `Path` wherever one is expected, and a `Path` passes
    wherever a `String` is expected. Slicing and `+` are `String` operations.
*/
class Path String;

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

/* One glob's matching policy and results, shared by its directory walk. */
static typedef struct Glob {
  Path pattern, Array matches;
  int rooted, directories, hidden;
} Glob;

// path spelling

/** Returns the extension of `path`'s last component, including its dot, or
    NULL when there is none. A leading or trailing dot does not start an
    extension, so `..` and `notes.` have none.
*/
meta native String Path.extension(Path path) {
  String base = path.basename();
  int dot = _extension_dot(base);
  return dot < 0 ? NULL : base[dot:];
}

/** Returns `path`'s last component without its extension. */
meta native String Path.stem(Path path) {
  String base = path.basename();
  int dot = _extension_dot(base);
  return dot < 0 ? base : base[:dot];
}

/** Returns the last component of `path`, ignoring trailing slashes. */
meta native Self Path.basename(Self path) {
  String trimmed = _trimmed(path);
  if (trimmed == "/") return trimmed;
  int slash = trimmed.rfind("/");
  return slash < 0 ? trimmed : trimmed[slash + 1:];
}

// queries

/** Reports whether `p` names a regular file, following links. */
int Path.is_file(Path p) => S_ISREG(_mode(p));

/** Reports whether this process may execute `path`, as the shell's `-x`. */
int Path.is_executable(Path path) => path && access(path, X_OK) == 0;

/** Returns the size of the file at `path` in bytes.
    Raises: `<not-found>` or `<io-fail>`.
*/
long Path.size(Path path) => (long) _stat("Path.size", path).st_size;

/** Returns the modification time of `path` in seconds since the epoch,
    with the fraction the filesystem records.
    Raises: `<not-found>` or `<io-fail>`.
*/
double Path.modified_time(Path path) {
  struct stat info = _stat("Path.modified_time", path);
#ifdef __APPLE__
  return info.st_mtimespec.tv_sec + info.st_mtimespec.tv_nsec / 1e9;
#else
  return info.st_mtim.tv_sec + info.st_mtim.tv_nsec / 1e9;
#endif
}

// listing and walking

/** Returns a lazy iterator over all paths below `root`. Each directory comes
    before its contents, and siblings appear in sorted order. The iterator
    lists symbolic links to directories without following them. It lists
    unreadable directories without their contents. It holds only unvisited
    paths. Yielded paths live in the active pool.

    ```x2c
    ~#include "path.x"
    ~int main(void) {
    Path source = "src";
    foreach (Path path in source.walk()) printf("%s\n", path);
    long units = source.walk().filter(%!(p) => p.str().endswith(".x")).count();
    ~  return units >= 0 ? 0 : 1;
    ~}
    ```

    Raises: `<not-found>` or `<io-fail>` when `root` cannot be listed, and
    `<io-fail>` from a pull when a directory vanishes during the walk.
*/
Iter Path.walk(Path root, Iter dest) {
  Array pending = [];
  _push_children(pending, root);
  return dest.init((Var) {0}, _walk_next, pending);
}

// globbing

/** Returns the existing paths that match the glob `pattern`, in sorted order.
    The search starts at the longest directory prefix without a wildcard,
    preserving its spelling in the pattern. It descends only as far as the
    pattern can match. As in a shell, a leading dot in a name matches only an
    explicit dot in the pattern. A trailing slash restricts matches to
    directories and appears on each returned path. If nothing matches, the
    result is an empty `List`.
*/
List Path.glob(Path pattern) {
  if (!pattern) return NULL;
  String text = pattern;
  const char *wildcard = strpbrk(text, "*?[\\");
  if (!wildcard) return pattern.exists() ? $(pattern) : NULL;
  int cut = wildcard - (const char *) text;
  while (cut && text[cut - 1] != '/') cut--;
  Path base = cut ? text[:cut] : NULL, root = base ? base : ".";
  Array matches = auto [];
  Glob g = {pattern, matches, !!base, text.endswith("/"),
            pattern.startswith(".") || "/." in pattern};
  if (root.is_dir()) _glob(g, root, _glob_depth(text[cut:]));
  return matches.sort();
}

/** Reports whether `p` names an existing file, following links. */
int Path.exists(Path p) => _mode(p) != 0;

/** Reports whether all of `path` matches the glob `pattern`. A path
    component that begins with a dot matches only a pattern component that
    begins with one, and a run of slashes matches a run of slashes.
*/
int Path.glob_match(Path pattern, Path path) =>
  pattern && path && _glob_match(pattern, path, path);

// changing the filesystem

/** Removes the file or symbolic link `path` when it exists.
    Raises: `<io-fail>` when it exists and cannot be removed.
*/
void Path.remove_file(Path path) {
  if (!path) return;
  if (unlink(path) && errno != ENOENT)
    File.path_error("Path.remove_file", path, errno);
}

/** Moves `source` to `target`, copying and removing when they are on
    different filesystems.
    Raises: `<not-found>` or `<io-fail>`.
*/
void Path.move_to(Path source, Path target) {
  if (!rename(source, target)) return;
  if (errno != EXDEV) File.path_error("Path.move_to", source, errno);
  source.copy_tree(target);
  source.remove_tree();
}

/** Removes `path` and everything below it when it exists.
    Symbolic links are removed, not followed. Removal continues past an
    entry that cannot be removed.
    Raises: `<io-fail>` naming the first path that could not be removed.
*/
void Path.remove_tree(Path path) {
  if (!path) return;
  String failed = NULL;
  int failure = 0;
  _remove_tree(path, failed, failure);
  if (failed) raise %(io-fail (operation "Path.remove_tree")
                      (path $failed) (errno $failure));
}

/** Copies `source` to `target`. The operation copies directories recursively,
    preserves symbolic links as links, and uses `Path.copy_file` for regular
    files.
    Raises: `<not-found>` or `<io-fail>`, with `EINVAL` when `source` is a
    directory and `target` is that directory or inside it.
*/
void Path.copy_tree(Path source, Path target) {
  struct stat info;
  if (!lstat(source, &info) && S_ISDIR(info.st_mode) &&
      %"$(target.absolute())/".startswith(%"$(source.absolute())/"))
    File.path_error("Path.copy_tree", target, EINVAL);
  _copy_tree(source, target);
}

/** Returns an absolute form of `path` with symbolic links resolved.
    Missing trailing components are appended to their resolved parent with
    `.` and `..` normalized, so a path that does not exist yet still has a
    stable identity.
    Raises: `<io-fail>` when a relative path needs the current directory and
    it cannot be read.
*/
Self Path.absolute(Self path) {
  char buffer[PATH_MAX];
  if (path && realpath(path, buffer)) return String.new(buffer);
  if (!path.startswith("/")) {
    if (!getcwd(buffer, sizeof(buffer)))
      File.path_error("Path.absolute", path, errno);
    path = Path.join(String.new(buffer), path);
  }
  Path result = "/";
  foreach (String part in path.split("/")) {
    if (!part || part == ".") continue;
    if (part == "..") {
      result = result.dirname();
      continue;
    }
    result = result.join(part);
    if (realpath(result, buffer)) result = String.new(buffer);
  }
  return result;
}

/** Returns the names in the directory `path`, sorted, without `.` and `..`.
    Raises: `<not-found>` or `<io-fail>`.
*/
List Path.list_dir(Path path) {
  if (!path) File.path_error("Path.list_dir", path, ENOENT);
  DIR *directory = opendir(path);
  if (!directory) File.path_error("Path.list_dir", path, errno);
  Array names = [], struct dirent *entry;
  while ((entry = readdir(directory)))
    if (strcmp(entry->d_name, ".") && strcmp(entry->d_name, ".."))
      names.push(String.new(entry->d_name));
  closedir(directory);
  return names.sort().list_free();
}

/** Creates the directory `p` and any missing parents.
    An existing directory is left as it is.
    Raises: `<io-fail>` when a component cannot be created or names an
    existing non-directory, or `<not-found>`.
*/
void Path.make_dirs(Path p) {
  if (!p) File.path_error("Path.make_dirs", p, ENOENT);
  if (p.is_dir()) return;
  Path parent = p.dirname();
  if (parent != p) parent.make_dirs();
  if (!mkdir(p, 0777)) return;
  int error = errno;
  if (error != EEXIST || !p.is_dir())
    File.path_error("Path.make_dirs", p, error == EEXIST ? ENOTDIR : error);
}

/** Returns the directory part of `path`: `.` when it has no slash and `/`
    for a path directly under the root.
*/
meta native Self Path.dirname(Self path) {
  String trimmed = _trimmed(path);
  int slash = trimmed.rfind("/");
  if (slash < 0) return ".";
  while (slash > 0 && trimmed[slash - 1] == '/') slash--;
  return slash ? trimmed[:slash] : "/";
}

/** Reports whether `p` names a directory, following links. */
int Path.is_dir(Path p) => S_ISDIR(_mode(p));

/** Copies the regular file `source` to `target`, replacing `target` and
    giving it `source`'s permission bits. A `target` that is already the same
    file as `source` is left as it is.
    Raises: `<not-found>` or `<io-fail>`, including for a directory `source`.
*/
void Path.copy_file(Path source, Path target) {
  File input = auto _open("Path.copy_file", source, "rb");
  struct stat info, existing;
  if (input.stat(&info)) File.path_error("Path.copy_file", source, errno);
  if (!stat(target, &existing) && existing.st_dev == info.st_dev &&
      existing.st_ino == info.st_ino)
    return;
  File output = auto _open("Path.copy_file", target, "wb");
  input.copy_to(output, NULL);
  if (output.flush()) File.path_error("Path.copy_file", target, errno);
  if (chmod(target, info.st_mode & 07777))
    File.path_error("Path.copy_file", target, errno);
}

/** Creates the symbolic link `link` pointing at `target`.
    Raises: `<io-fail>` when the link cannot be created.
*/
void Path.symlink_to(Path link, Path target) {
  if (symlink(target, link)) File.path_error("Path.symlink_to", link, errno);
}

// whole files and temporary directories

/** Returns the contents of the file at `path`, or NULL when it is empty.
    Raises: `<not-found>`, `<io-fail>`, or `<bad-arg>` when the file contains
    a NUL byte.
*/
String Path.read_text(Path path) =>
  _open("Path.read_text", path, "r").string_close();

/** Replaces the contents of the file at `path` with `text`.
    Raises: `<not-found>` when the directory does not exist, or `<io-fail>`.
*/
void Path.write_text(Path path, String text) {
  File output = auto _open("Path.write_text", path, "w");
  output.write_all(text, text.len());
  if (output.flush()) File.path_error("Path.write_text", path, errno);
}

/** Replaces the file at `path` with the bytes of `buf`.
    A null or empty buffer writes an empty file.
    Raises: `<not-found>` when the directory does not exist, or `<io-fail>`.
*/
void Path.write_buffer(Path path, Buffer buf) {
  File output = auto _open("Path.write_buffer", path, "wb");
  output.write_buffer(buf);
  if (output.flush()) File.path_error("Path.write_buffer", path, errno);
}
$region.effect(Path.write_buffer, %(summary 0 ()));

/** Creates a new private directory under `TMPDIR`, or `/tmp`, and returns
    its path. The caller removes it, usually with `Path.remove_tree`.
    Raises: `<io-fail>` when the directory cannot be created.
*/
Path Path.temp_dir(void) {
  const char *parent = getenv("TMPDIR");
  Path root = parent && *parent ? String.new(parent) : "/tmp";
  String pattern = root.join("x2c-XXXXXX");
  char *created = xmemdup(pattern, pattern.len() + 1);
  if (!mkdtemp(created)) File.path_error("Path.temp_dir", root, errno);
  return String.new(created);
}

/** Joins each supplied path to `base` with one separating slash.
    An absolute component replaces the accumulated path. With no components,
    returns `base`; null components leave the accumulated path unchanged.
*/
meta native Self Path.join(Self base, List @names) {
  foreach (Path name in names) {
    if (!name) continue;
    if (!base || name.startswith("/")) base = name;
    else base = base.endswith("/") ? %"$base$name" : %"$base/$name";
  }
  return base;
}

static String _trimmed(String path) {
  int length = path.len();
  while (length > 1 && path[length - 1] == '/') length--;
  return path[:length];
}

// The last dot of `base` starts an extension unless it begins or ends it.
static int _extension_dot(String base) {
  int dot = base.rfind(".");
  return dot > 0 && dot < base.len() - 1 ? dot : -1;
}

static int _mode(Path p) {
  struct stat info;
  return p && stat(p, &info) == 0 ? info.st_mode : 0;
}

static struct stat _stat(String operation, String path) {
  struct stat info;
  if (!path) File.path_error(operation, path, ENOENT);
  if (stat(path, &info)) File.path_error(operation, path, errno);
  return info;
}

static int _walk_next(Iter iter, Var *out) {
  Array pending = iter.state;
  if (!pending.len()) return 0;
  String path = pending.take_last();
  if (_descends(path)) _push_children(pending, path);
  *out = path;
  return 1;
}

static int _descends(String path) {
  struct stat info;
  return lstat(path, &info) == 0 && S_ISDIR(info.st_mode) &&
         access(path, R_OK | X_OK) == 0;
}

/* Pushes a directory's children so the next pop yields the first sorted
   name. */
static void _push_children(Array pending, Path directory) {
  List children = directory.list_dir().reverse();
  foreach (String name in children) pending.push(directory.join(name));
}

/* The depth a walk needs for `components`: one level per component, or -1
   for any depth once a component is `**`. */
static int _glob_depth(String components) {
  int depth = 0;
  foreach (String part in components.split("/")) {
    if (!part) continue;
    if (part == "**") return -1;
    depth++;
  }
  return depth;
}

static void _glob(Glob &g, Path directory, int depth) {
  foreach (String name in directory.list_dir()) {
    Path child = directory.join(name);
    String candidate = child;
    if (!g.rooted) candidate = candidate[2:];
    if (g.directories) candidate = %"$candidate/";
    if (g.pattern.glob_match(candidate) &&
        (!g.directories || child.is_dir())) g.matches.push(candidate);
    if (depth != 1 && (g.hidden || !name.startswith(".")) && _descends(child))
      _glob(g, child, depth - 1);
  }
}

/* A `**` matches any text up to a component's leading dot. A `**`
   component matches whole components, and a run of them acts as one. */
static int _globstar(
  const char *pattern, const char *text, const char *origin) {
  const char *rest = pattern + 2;
  int components = *rest == '/';
  while (components && rest[1] == '*' && rest[2] == '*' && rest[3] == '/')
    rest += 3;
  for (const char *ch = text;; ch++) {
    if ((!components || ch == text || ch[-1] == '/') &&
        _glob_match(rest + components, ch, origin))
      return 1;
    if (!*ch || _hidden(ch, origin)) return 0;
  }
}

/* A `*` cannot cross a slash, and each slash run in the pattern meets a
   slash run in the text, so only the latest `*` ever needs to consume more
   text. A name that begins with a dot matches only a pattern that spells the
   dot, as in a shell: no wildcard matches a component's leading dot, though
   a `**` component can match zero directories before such a name. */
static int _glob_match(
  const char *pattern, const char *text, const char *origin) {
  const char *star = NULL, *resume = NULL, *next;
  for (;;) {
    if (!*pattern) {
      if (!*text) return 1;
    }
    else if (_hidden(text, origin) && !_passes_dot(pattern)) {}
    else if (pattern[0] == '*' && pattern[1] == '*') {
      if (_globstar(pattern, text, origin)) return 1;
    }
    else if (*pattern == '*') {
      pattern = star = pattern + 1;
      resume = text;
      continue;
    }
    else if (*pattern == '/' && *text == '/') {
      while (*pattern == '/') pattern++;
      while (*text == '/') text++;
      star = NULL;
      continue;
    }
    else if ((next = _glob_step(pattern, text))) {
      pattern = next;
      text++;
      continue;
    }
    if (!star || !*resume || *resume == '/') return 0;
    pattern = star;
    text = ++resume;
  }
}

static int _hidden(const char *text, const char *origin) =>
  *text == '.' && (text == origin || text[-1] == '/');

/* A pattern continues at a component's leading dot only where it spells
   the dot, or where a `**` component matches no directories before it. */
static int _passes_dot(const char *pattern) =>
  *pattern == '.' || (pattern[0] == '\\' && pattern[1] == '.') ||
  !strncmp(pattern, "**/", 3);

/* Returns the pattern after a `?`, class, or literal that matches the
   character at `text`, or NULL. */
static const char *_glob_step(const char *pattern, const char *text) {
  if (!*text || *text == '/') return NULL;
  if (*pattern == '?') return pattern + 1;
  if (*pattern == '[') {
    const char *rest = pattern + 1;
    int matched = _class_match(rest, (unsigned char) *text);
    if (matched >= 0) return matched ? rest : NULL;
  }
  if (*pattern == '\\' && pattern[1]) pattern++;
  return *pattern == *text ? pattern + 1 : NULL;
}

/* A `]` that opens a class is a member, as in a shell. */
static int _class_match(const char *&pattern, unsigned char value) {
  const char *ch = pattern, int negate = *ch == '!' || *ch == '^';
  if (negate) ch++;
  const char *first_member = ch;
  int matched = 0;
  while (*ch && (*ch != ']' || ch == first_member)) {
    unsigned char first = *ch++;
    if (*ch == '-' && ch[1] && ch[1] != ']') {
      ch++;
      unsigned char last = *ch++;
      if (value >= first && value <= last) matched = 1;
    }
    else if (value == first) matched = 1;
  }
  if (*ch != ']') return -1;
  pattern = ch + 1;
  return negate ? !matched : matched;
}

/* Held descriptors keep traversal inside directories opened without following
   links. Each entry's paths are released before the next, however large the
   tree; only a reported failure's path is kept. */
static void _remove_entries(
  int descriptor, Path path, String &failed, int &failure) {
  DIR *directory = fdopendir(descriptor);
  if (!directory) {
    close(descriptor);
    return;
  }
  struct dirent *entry;
  while ((entry = readdir(directory))) {
    if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
    Context context = auto Context.open_isolated();
    String child_failed = NULL;
    int child_failure = 0;
    _remove_entry(
      dirfd(directory), entry->d_name, path.join(String.new(entry->d_name)),
      child_failed, child_failure);
    if (child_failed && !failed) {
      failed = context.export(child_failed);
      failure = child_failure;
    }
  }
  closedir(directory);
}

static void _remove_entry(
  int parent, const char *name, Path path,
  String &failed, int &failure) {
  int descriptor = openat(
    parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
  if (descriptor >= 0) {
    struct stat info;
    int status = fstat(descriptor, &info), error = errno;
    if (status || !S_ISDIR(info.st_mode)) {
      close(descriptor);
      if (!failed) failed = path, failure = status ? error : ENOTDIR;
      return;
    }
    _remove_entries(descriptor, path, failed, failure);
    if (unlinkat(parent, name, AT_REMOVEDIR) && !failed)
      failed = path, failure = errno;
    return;
  }

  struct stat info;
  if (fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW)) {
    if (errno != ENOENT && !failed) failed = path, failure = errno;
    return;
  }
  int flags = S_ISDIR(info.st_mode) ? AT_REMOVEDIR : 0;
  if (unlinkat(parent, name, flags) && !failed)
    failed = path, failure = errno;
}

static void _remove_tree(Path path, String &failed, int &failure) {
  int parent = open(
    path.dirname(), O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  if (parent < 0) {
    if (errno != ENOENT && !failed) failed = path, failure = errno;
    return;
  }
  String name = path.basename();
  _remove_entry(parent, name == "/" ? "." : name, path, failed, failure);
  close(parent);
}

static void _copy_tree(Path source, Path target) {
  struct stat info;
  if (lstat(source, &info)) File.path_error("Path.copy_tree", source, errno);
  if (S_ISLNK(info.st_mode)) {
    char buffer[PATH_MAX];
    ssize_t length = readlink(source, buffer, sizeof(buffer) - 1);
    if (length < 0) File.path_error("Path.copy_tree", source, errno);
    buffer[length] = 0;
    if (symlink(buffer, target))
      File.path_error("Path.copy_tree", target, errno);
  }
  else if (S_ISDIR(info.st_mode)) {
    target.make_dirs();
    foreach (String name in source.list_dir())
      _copy_tree(source.join(name), target.join(name));
    if (chmod(target, info.st_mode & 07777))
      File.path_error("Path.copy_tree", target, errno);
  }
  else source.copy_file(target);
}

/* A directory opens for reading, and its first read would raise without the
   path. */
static File _open(String operation, Path path, const char *mode) {
  if (!path) File.path_error(operation, path, ENOENT);
  File file = fopen(path, mode);
  if (!file) File.path_error(operation, path, errno);
  struct stat info;
  if (!file.stat(&info) && S_ISDIR(info.st_mode)) {
    file.close();
    File.path_error(operation, path, EISDIR);
  }
  return file;
}
