/*  file.x -- `File` I/O operations and stream handling

    Copyright (c) 2025 Gary William Flake.

    A `File` is a native stdio stream. Hashing, equality, and ordering use
    the stream's handle identity. Raw reads and copies report status separately
    from the bytes they move. Other results, stream position, buffering, and
    error indicators follow stdio unless an operation documents otherwise.
    The standard streams are borrowed from the process.

    `String` adapters canonicalize through the active pool chain. A returned
    identity may already belong to an ancestor and lives until its actual
    owning pool is released; NULL is the empty `String`.
*/

#pragma once

#include <sys/stat.h>
#include <stdio.h>
#include "common.x"

#include "error-macros.x"
#include "cleanup.x"

/** Names a native stdio stream handle.
    A successful open returns an owned stream. `Stdin`, `Stdout`, and `Stderr`
    are borrowed. An alias does not retain a stream, and closing one
    invalidates every alias.
*/
typedef FILE *File;

protocol FILE *(T) {
  int   T.close(T)                                   = fclose;
  int   T.pclose(T)                                  = pclose;
  int   T.eof(T)                                     = feof;
  int   T.error(T)                                   = ferror;
  int   T.flush(T)                                   = fflush;
  int   T.purge(T)                                   = fflush;
  int   T.getc(T)                                    = fgetc;
  int   T.fileno(T)                                  = fileno;
  int   T.getpos(T, fpos_t *)                        = fgetpos;
  int   T.setpos(T, const fpos_t *)                  = fsetpos;
  int   T.seek(T, long, int)                         = fseek;
  int   T.seeko(T, off_t, int)                       = fseeko;
  int   T.setvbuf(T, char *, int, size_t)            = setvbuf;
  int   T.va_printf(T, const char *, va_list)        = vfprintf;
  int   T.va_scanf(T, const char *, va_list)         = vfscanf;
  long  T.tell(T)                                    = ftell;
  off_t T.tello(T)                                   = ftello;
  void  T.clearerr(T)                                = clearerr;
  void  T.rewind(T)                                  = rewind;
  void  T.setbuf(T, char *)                          = setbuf;
}

/*  The adoption row sits beside the declaration. The native alias #defines
    then emit into this unit's header. */
protocol FILE *(File);

extern File Stdin, Stdout, Stderr;

/** Reports `<data>` when a raw `File` read produced bytes, `<eof>` at clean
    EOF, or `<error>` for invalid arguments. Host read failures transfer
    `<io-fail>` instead of returning `<error>`.
*/
typedef Symbol FileReadStatus;

$cleanup.by(File, close);
$region.effect(File.cleanup, %(free));

#include "string/string.x"
#include "block.x"
#include "buffer.x"
#include "exception.x"
#include "var/var.x"
#include "iter.x"

#include <unistd.h>
#include <stdarg.h>
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// reading text

/** Reads one raw line into a canonical `String`.
    Includes the newline when present. Clean EOF and `<error>` both map
    to NULL. Prefer `File.readline_into` or `File.iter` when raw status and
    bytes should remain separate.
    Raises: `<io-fail>` on a stream read error, `<bad-arg>` when returned bytes
    are not valid `String` text, `<size-limit>` when the line cannot be
    represented, or `<alloc-fail>` while constructing the result.
*/
String File.readline(File file) {
  Block line = auto Block.new(sizeof(char));
  line.reserve(BUFSIZ);
  FileReadStatus status = file.readline_into(line);
  return status == <data> ? _text(line.bytes, line.length) : NULL;
}

/** Reads up to `size` bytes into a canonical `String`.
    Reading starts at the current stream position and returns NULL when no
    bytes are read. Prefer `File.read_into` for raw bytes and explicit status.
    Raises: `<bad-arg>` for a negative `size`, `<size-limit>` when the
    requested `String` cannot be represented, `<bad-arg>` when the bytes
    contain an embedded NUL, `<io-fail>` on a stream read error, or
    `<alloc-fail>` while constructing the result.
*/
String File.readblock(File file, long size) {
  if (size < 0) raise %(bad-arg (operation "File.readblock") (size $size));
  size_t requested = (size_t) size;
  String buffer = String.malloc(_string_allocation(requested));
  defer if (buffer != NULL) buffer.free();
  size_t count = file.read(buffer, 1, requested);
  _check_read(file);
  String text = _finish_text(buffer, count);
  buffer = NULL;
  return text;
}

/** Reads the remaining text, then closes `file` on return or transfer.
    The close result is discarded, so a close failure is not reported. The
    stream and all of its aliases are invalid afterward.
    Raises: the same causes as `File.string`.
*/
String File.string_close(File file) {
  defer file.close();
  return file.string();
}

// raw reads

/** Reads the remaining stream bytes into caller-owned storage. With valid
    inputs, the call clears `dest` before reading. It returns `<data>` if it
    read any bytes or `<eof>` at clean EOF. If either input is `Null` or the
    `Block` width differs from one, the call returns `<error>` without raising
    and leaves a nonnull `dest` unchanged. A read failure transfers control and
    leaves any bytes already read in `dest`.
    Raises: `<io-fail>` on a stream read error, or the cause reported by
    `Block.append` when the destination cannot grow.
*/
FileReadStatus File.read_into(File f, Block dest) {
  if (!f || dest == NULL || dest.width != sizeof(char)) return <error>;
  dest.clear();
  unsigned char bytes[BUFSIZ], size_t count;
  while ((count = fread(bytes, 1, sizeof(bytes), f)) > 0)
    dest.append(bytes, count);
  _check_read(f);
  return dest.length ? <data> : <eof>;
}

// writing

/** Writes every requested byte unless the stream reports failure.
    A null stream or a null pointer with nonzero size returns zero without
    raising; every other outcome returns nonzero or transfers. A transfer may
    leave a prefix already written.
    Raises: `<io-fail>` on a short or failed write, which does not return
    here.
*/
int File.write_all(File file, const void *ptr, size_t size) {
  if (!file || (!ptr && size)) return 0;
  _write_bytes(file, ptr, size, NULL);
  return 1;
}

/** Writes the bytes stored in `buf` unless the stream reports failure.
    A null stream returns zero without raising. A null or empty `buf` writes
    nothing and returns nonzero. A transfer may leave a prefix already written.
    Raises: `<io-fail>` on a short or failed write.
*/
int File.write_buffer(File file, Buffer buf) {
  if (!file) return 0;
  if (!buf) return 1;
  return file.write_all(buf.content.bytes, buf.content.length);
}

/** Copies the remaining bytes from `source` to `output`.
    A null stream returns zero without raising; every other outcome returns
    nonzero or transfers. When `copied` is nonnull it receives the number of
    bytes written, including the partial count a catch observes after a
    failure.
    Raises: `<io-fail>` on a source read or destination write failure.
*/
int File.copy_to(File source, File output, size_t &?copied) {
  if (copied) copied = 0;
  if (!source || !output) return 0;
  unsigned char bytes[BUFSIZ], size_t count;
  while ((count = fread(bytes, 1, sizeof(bytes), source)) > 0)
    _write_bytes(output, bytes, count, copied);
  _check_read(source);
  return 1;
}

// line iteration

/** Returns an iterator over the lines of `file`.
    The caller supplies `dest`; each pull yields one line as a `String`,
    including its newline when present, with the canonical pool-chain
    lifetime that this module's design notes describe.
    The iterator borrows `file`, which must remain open through every pull.
    Clean EOF exhausts the iterator and releases its line storage. Abandoning
    it before exhaustion leaves that `Scope`-owned `Block` until its `Scope` is
    cleaned up. A null `dest` returns NULL; a null `file` initializes `dest` as
    exhausted.
    Raises: `<alloc-fail>` while initializing. Pulling may raise the same
    causes as `File.readline`; none return to the pull, and a transfer releases
    the iterator's line storage.
*/
Iter File.iter(File file, Iter dest) {
  if (dest == NULL) return NULL;
  if (!file) return dest.init((Var) {0}, NULL, (Var) { .u64 = 0 });
  auto Block line = Block.new(sizeof(char));
  line.reserve(BUFSIZ);
  dest.init(file, _next_line, line);
  line = NULL;
  return dest;
}

/** Yields each line of `file` into a reused `Buffer` without interning.
    Start the caller-owned `cursor` at zero. The first pull allocates one
    `Scope`-owned `Buffer` and stores it in `out`; later pulls reuse that
    `Buffer` via `File.readline_buffer`, overwriting previous line bytes.
    Clean EOF or a raised read failure frees the `Buffer` and sets `out` to
    NULL; abandoning the loop early leaves it until its owning `Scope` closes.
    `foreach (Buffer line in file)` selects this cursor.
    Raises: the same causes as `File.readline_buffer`, or `<alloc-fail>`
    when allocating the line `Buffer`.
*/
int Buffer.try_next(File file, int &cursor, Buffer &out) {
  if (cursor < 0) return 0;
  if (!file) {
    if (cursor > 0 && out != NULL) out.free();
    out = NULL;
    cursor = -1;
    return 0;
  }
  int fresh = !cursor;
  if (!fresh && out == NULL) return 0;
  Buffer line = fresh ? Buffer.new() : out;
  int keep = 0;
  defer if (!keep) {
    line.free();
    out = NULL;
    cursor = -1;
  }
  if (fresh) line.reserve(BUFSIZ);
  if (file.readline_buffer(line) != <data>) return 0;
  out = line;
  cursor = 1;
  keep = 1;
  return 1;
}

/** Reads one raw line into caller-owned byte storage. With valid inputs, the
    call clears `dest` before reading and keeps the newline if present. It
    returns `<data>` if it read any bytes or `<eof>` at clean EOF. If either
    input is `Null` or the `Block` width differs from one, the call returns
    `<error>` without raising and leaves a nonnull `dest` unchanged. A read
    failure transfers control and leaves any bytes already read in `dest`.
    Raises: `<io-fail>` on a stream read error, or `<size-limit>` or
    `<alloc-fail>` when the destination cannot grow.
*/
FileReadStatus File.readline_into(File f, Block dest) {
  if (!f || dest == NULL || dest.width != sizeof(char)) return <error>;
  dest.clear();
  int error = 0;
  if (_read_raw_line(f, dest, error)) x2c_io_fail(<read>, error);
  return dest.length ? <data> : <eof>;
}

/** Reads one line into a caller-owned `Buffer` without interning it. With
    valid inputs, the call clears `dest` before reading and keeps the newline
    if present. It returns `<data>` if it read any bytes or `<eof>` at clean
    EOF. If either input is null, the call returns `<error>` without raising
    and leaves a nonnull `dest` unchanged. A read failure transfers control and
    leaves any bytes already read in `dest`.
    Raises: `<bad-arg>` on an embedded NUL, `<io-fail>` on a stream read
    error, or `<size-limit>` or `<alloc-fail>` when `dest` cannot grow.
*/
FileReadStatus File.readline_buffer(File f, Buffer dest) {
  if (!f || dest == NULL) return <error>;
  dest.clear();
  int error = 0, nul = 0;
  int failed = _read_text_line(f, dest, error, nul);
  if (nul) {
    dest.clear();
    raise %(bad-arg (operation "File.readline_buffer")
            (reason "embedded NUL"));
  }
  _sync_line_state(dest);
  if (failed) x2c_io_fail(<read>, error);
  return dest.content.length ? <data> : <eof>;
}

// stdio wrappers

/** Reads a native line into `str` and returns `str`, or NULL at EOF or error.
    At most `size - 1` bytes are stored followed by NUL, and a newline is kept
    when it fits.
*/
inline char *File.gets(File f, char *str, int size) => fgets(str, size, f);

/** Writes one byte and returns it as an unsigned char, or EOF on failure. */
inline int File.putc(File file, int c) => fputc(c, file);

/** Writes a NUL-terminated C string.
    Returns a nonnegative value on success or EOF on failure.
*/
inline int File.puts(File file, const char *s) => fputs(s, file);
$region.effect(File.puts, %(summary 0 ()));

/** Writes one native `int` and returns `w`, or EOF on a short write. */
inline int File.putw(File file, int w) =>
  fwrite(&w, sizeof(w), 1, file) == 1 ? w : EOF;

/** Reads one native `int`, or returns EOF if a full word is unavailable. If
    the stored value can equal EOF, check the stream indicators to distinguish
    that value from the sentinel.
*/
inline int File.getw(File file) {
  int word;
  return fread(&word, sizeof(word), 1, file) == 1 ? word : EOF;
}

/** Requests line buffering for `file` and returns zero.
    The underlying `setvbuf` result is intentionally not exposed.
*/
inline int File.setlinebuf(File file) {
  setvbuf(file, NULL, _IOLBF, 0);
  return 0;
}

/** Pushes one byte back and returns it, or EOF when it cannot be pushed. */
inline int File.ungetc(File file, int c) => ungetc(c, file);

/** Reads up to `nitems` elements and returns the number read. */
inline size_t File.read(File file, void *ptr, size_t size, size_t nitems) =>
  fread(ptr, size, nitems, file);

/** Writes up to `nitems` elements and returns the number written. */
inline size_t File.write(
  File file, const void *ptr, size_t size, size_t nitems) =>
    fwrite(ptr, size, nitems, file);

/** Installs caller-supplied buffering, or disables buffering for a null `buf`.
    A nonnull buffer is borrowed until the stream closes or buffering changes.
*/
inline void File.setbuffer(File file, char *buf, int size) {
  setbuffer(file, buf, size);
}

/** Formats values into `file`.
    Returns the character count or a negative value on failure.
*/
int File.printf(File file, const char *format, ...) {
  va_list ap;
  va_start(ap, format);
  int result = file.va_printf(format, ap);
  va_end(ap);
  return result;
}

/** Scans values from `file`, returning the assignment count or EOF. */
int File.scanf(File file, const char *format, ...) {
  va_list ap;
  va_start(ap, format);
  int result = file.va_scanf(format, ap);
  va_end(ap);
  return result;
}

// identity and rendering

/** Returns a handle-identity hash consistent with `File.equal`. */
unsigned File.hash(File file) => Var.new(<p48>, file).hash();

/** Reports whether `x` and `y` are the same native stream handle. */
int File.equal(File x, File y) => (void *) x == (void *) y;

/** Returns a readable handle and descriptor representation without reading. */
String File.repr(File file) {
  if (!file) return Var.pointer_string(file);
  return "<File:%p, fd:%d>".printf(file, file.fileno());
}

/** For a nonnull handle, calls `File.string` to read from the current
    position through EOF. The result is a canonical `String` that remains live
    until its owning pool is released, or NULL when no bytes remain. Read
    failures follow `File.string`. A null handle returns its pointer
    representation without reading.
*/
String File.str(File file) => file ? file.string() : Var.pointer_string(file);

/** Reads the remaining stream into one canonical `String`.
    Starts at the current position, advances through EOF, and returns NULL when
    no bytes remain.
    Raises: `<io-fail>` on a stream read error, `<bad-arg>` when returned bytes
    contain an embedded NUL, `<size-limit>` when the `String` cannot be
    represented, or `<alloc-fail>` while constructing the result.
*/
String File.string(File file) {
  struct stat statbuf = {0};
  off_t position = file.tello();
  if (position >= 0 && file.stat(&statbuf) == 0 && S_ISREG(statbuf.st_mode) &&
      statbuf.st_size > position) {
    uintmax_t remaining = (uintmax_t) (statbuf.st_size - position);
    _string_allocation(remaining);
    return _regular_text(file, (size_t) remaining);
  }
  Block content = auto Block.new(sizeof(char));
  _append_rest(content, file);
  return _text(content.bytes, content.length);
}

/** Writes metadata for `file` into `buf`.
    Returns zero on success or -1 on a native error.
*/
inline int File.stat(File file, struct stat *buf) => fstat(file.fileno(), buf);

/** Appends the readable pointer representation of `file` to `out`. */
Buffer File.write_repr(File file, Buffer out) {
  if (!file) return Var.write_pointer_repr(file, out);
  return out.printf("<File:%p, fd:%d>", file, file.fileno());
}

// lifecycle

/** Opens the filesystem path named by `s`.
    The caller owns a successful stream and must close it. A missing path
    raises `<not-found>`; another host failure raises `<io-fail>`; and a null
    path or mode raises `<bad-arg>`. Host failures carry the path, operation,
    and captured errno.
*/
File String.open(String s, const char *mode) => _open_path(s, mode, <open>);

/** Opens `path` with the requested stdio mode.
    The caller owns a successful stream and must close it. A missing path
    raises `<not-found>`; another host failure raises `<io-fail>`; and a null
    path or mode raises `<bad-arg>`. Host failures carry the path, operation,
    and captured errno.
*/
File File.open(const char *path, const char *mode) =>
  _open_path(path, mode, <open>);

/** Wraps an open file descriptor in a `File` stream.
    On success the returned stream owns `fildes`, which must be closed through
    the stream. On failure the caller still owns the descriptor. A host failure
    raises `<io-fail>` with the operation and captured errno; a null mode
    raises `<bad-arg>`.
*/
File File.fdopen(int fildes, const char *mode) {
  if (!mode) raise %(bad-arg (operation <fdopen>));
  File file = fdopen(fildes, mode);
  if (file) return file;
  int error = errno;
  x2c_io_fail(<fdopen>, error);
}

/** Opens a process pipe with the requested mode.
    The caller owns a successful stream and must finish it with `File.pclose`
    to close the pipe and collect the child status. A host failure raises
    `<not-found>` for `ENOENT` or `<io-fail>` otherwise, with the command as
    `path`, operation, and captured errno; a null command or mode raises
    `<bad-arg>`.
*/
File File.popen(const char *cmd, const char *mode) {
  if (!cmd || !mode) raise %(bad-arg (operation <popen>));
  File file = popen(cmd, mode);
  if (file) return file;
  int error = errno;
  File.path_error(<popen>, cmd, error);
}

/** Reuses `file` for a newly opened path and mode.
    This consumes the original stream even when the native reopen fails; after
    a transfer the caller must not close or reuse the old handle. A missing
    path raises `<not-found>`; another host failure raises `<io-fail>`; and a
    null stream, path, or mode raises `<bad-arg>`. Host failures carry the
    path, operation, and captured errno.
*/
Self File.reopen(Self file, const char *path, const char *mode) {
  if (!file || !path || !mode) raise %(bad-arg (operation <reopen>));
  File opened = freopen(path, mode, file);
  if (opened) return opened;
  int error = errno;
  File.path_error(<reopen>, path, error);
}

// errors

/** Raises `<not-found>` when `error` is `ENOENT` and `<io-fail>` otherwise,
    with `operation`, `path`, and `errno` details.
*/
void File.path_error(Var operation, String path, int error) {
  if (error == ENOENT)
    raise %(not-found (operation $operation) (path $path) (errno $error));
  raise %(io-fail (operation $operation) (path $path) (errno $error));
}

/** Publishes the process's borrowed standard streams as `File` globals.
    The globals do not take ownership or arrange cleanup of the native streams.
*/
void File.initialize(void) {
  Stdin = stdin;
  Stdout = stdout;
  Stderr = stderr;
}

int File.close(File);
$region.effect(File.close, %(free));
$region.effect(File.open, %(summary 0 ()));
$region.effect(File.fdopen, %(summary 0 ()));
$region.effect(File.popen, %(summary 0 ()));
$region.effect(String.open, %(summary 0 ()));
$region.effect(File.readline_buffer, %(summary 0 ()));
$region.effect(File.write_buffer, %(summary 0 ()));
$region.effect(File.readline, %(alloc pool));
$region.effect(File.readblock, %(alloc pool));
$region.effect(File.repr, %(alloc pool));
$region.effect(File.str, %(alloc pool));
$region.effect(File.string, %(alloc pool));
$region.effect(File.string_close, %(free pool));
$region.effect(File.reopen, %(summary 0 ((0 return))));
$region.effect(File.gets, %(summary 0 ((1 return))));
$region.effect(File.write_repr, %(summary 0 ((1 return))));
$region.effect(File.iter, %(summary 0 ((0 (param 1)) (1 return))));
$region.effect(File.setbuffer, %(summary 0 ((1 (param 0)))));

static String _text(const void *bytes, size_t length) {
  if (!length) return NULL;
  int allocation = _string_allocation(length);
  _validate_text(bytes, length);
  return x2c_string_from_bytes(bytes, allocation - 1);
}

static int _string_allocation(size_t length) {
  if (length >= INT_MAX) raise %(size-limit (size $length));
  return (int) length + 1;
}

/* Callers supply live byte storage whenever length is nonzero. */
static void _validate_text(const void *bytes, size_t length) {
  if (!length) return;
  if (memchr(bytes, '\0', length))
    raise %(bad-arg (operation "File.text") (reason "embedded NUL"));
}

/* One logical line is one locked operation. The defer unlocks before return or
   any allocation cause transfers out. */
static int _read_raw_line(File f, Block dest, int &error) {
  flockfile(f);
  defer funlockfile(f);
  unsigned char chunk[1024];
  size_t count = 0;
  int c;
  while ((c = getc_unlocked(f)) != EOF) {
    chunk[count++] = (unsigned char) c;
    if (c == '\n') {
      dest.append(chunk, count);
      count = 0;
      break;
    }
    if (count == sizeof(chunk)) {
      dest.append(chunk, count);
      count = 0;
    }
  }
  if (count) dest.append(chunk, count);
  int failed = ferror(f);
  error = failed ? errno : 0;
  return failed;
}

static int _read_text_line(File f, Buffer dest, int &error, int &nul) {
  flockfile(f);
  defer funlockfile(f);
  char chunk[1024];
  size_t count = 0;
  int c;
  while ((c = getc_unlocked(f)) != EOF) {
    if (!c) { nul = 1; return 0; }
    chunk[count++] = (char) c;
    if (c == '\n') {
      dest.content.append(chunk, count);
      count = 0;
      break;
    }
    if (count == sizeof(chunk)) {
      dest.content.append(chunk, count);
      count = 0;
    }
  }
  if (count) dest.content.append(chunk, count);
  int failed = ferror(f);
  error = failed ? errno : 0;
  return failed;
}

/* dest holds at most one line with any newline only at its final byte. */
static void _sync_line_state(Buffer dest) {
  size_t length = dest.content.length;
  const char *bytes = dest.content.bytes;
  if (!length || bytes[length - 1] == '\n') {
    dest.pos = dest._indent = 0;
    return;
  }
  size_t spaces = 0;
  while (spaces < length && bytes[spaces] == ' ') spaces++;
  dest.pos = length;
  dest._indent = spaces;
}

/* Validates and canonicalizes an owned text buffer. `intern_free` consumes
   the temporary allocation and returns the canonical String. */
static String _finish_text(String text, size_t length) {
  _validate_text(text, length);
  char *out = text;
  out[length] = '\0';
  return text.intern_free();
}

static void _check_read(File file) {
  if (!ferror(file)) return;
  int error = errno;
  x2c_io_fail(<read>, error);
}

/* A regular file's observed extent is a sizing hint. After reading that many
   bytes, probe once for concurrent growth before accepting EOF. */
static String _regular_text(File file, size_t requested) {
  int allocation = _string_allocation(requested);
  String first = String.malloc(allocation), Block content = NULL;
  defer {
    if (first != NULL) first.free();
    if (content != NULL) content.free();
  }
  size_t count = fread(first, 1, requested, file);
  _check_read(file);
  int next = count < requested ? EOF : _probe(file);
  if (next == EOF) {
    String text = _finish_text(first, count);
    first = NULL;
    return text;
  }
  content = Block.new(sizeof(char));
  if (count >= INT_MAX - 1) raise %(size-limit (size $count));
  _append_text(content, first, count);
  first.free();
  first = NULL;
  unsigned char byte = (unsigned char) next;
  content.append(&byte, 1);
  _append_rest(content, file);
  return _text(content.bytes, content.length);
}

static int _probe(File file) {
  int next = fgetc(file);
  if (next == EOF) _check_read(file);
  return next;
}

static void _append_rest(Block content, File file) {
  unsigned char bytes[BUFSIZ], size_t count;
  while ((count = fread(bytes, 1, sizeof(bytes), file)) > 0)
    _append_text(content, bytes, count);
  _check_read(file);
}

static void _append_text(Block content, const void *bytes, size_t count) {
  if (count >= INT_MAX - content.length) {
    size_t size = content.length + count;
    raise %(size-limit (size $size));
  }
  _validate_text(bytes, count);
  content.append(bytes, count);
}

/* Writes every byte or raises. `written` accumulates the accepted bytes, so
   a catch still sees the partial count a failed write left behind. */
static void _write_bytes(
  File file, const void *ptr, size_t size, size_t *written) {
  const unsigned char *bytes = ptr, size_t offset = 0;
  defer if (written) *written += offset;
  while (offset < size) {
    size_t count = fwrite(bytes + offset, 1, size - offset, file);
    if (!count) {
      int error = errno;
      x2c_io_fail(<write>, error);
    }
    offset += count;
  }
}

/* File.iter installs this callback only for a nonnull borrowed File. */
static int _next_line(Iter iter, Var *out) {
  File file = iter.obj;
  Block line = iter.state;
  if (line == NULL) return 0;
  int keep = 0;
  defer if (!keep) {
    line.free();
    iter.state = void;
  }
  FileReadStatus status = file.readline_into(line);
  if (status != <data>) return 0;
  *out = _text(line.bytes, line.length);
  keep = 1;
  return 1;
}

static File _open_path(const char *path, const char *mode, Symbol op) {
  if (!path || !mode) raise %(bad-arg (operation $op));
  File file = fopen(path, mode);
  if (file) return file;
  int error = errno;
  File.path_error(op, path, error);
}
