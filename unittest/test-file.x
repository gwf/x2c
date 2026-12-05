/*  test-file.x -- unit tests for file helpers */

#include "test-support.x"
#include "test-macros.x"
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef struct FileLockProbe {
  File file;
  int acquired;
} FileLockProbe;

static void *_file_lock_probe(void *opaque) {
  FileLockProbe *probe = opaque;
  probe.acquired = ftrylockfile(probe.file) == 0;
  if (probe.acquired) funlockfile(probe.file);
  return NULL;
}

static void _expect_file_io_error(List detail, Symbol operation, int error) {
  EXPECT_TRUE(detail.assoc(<operation>).symbol() == operation);
  EXPECT_INT_EQ(detail.assoc(<"errno">).integer(), error);
}


static void _expect_file_read_error(List detail) {
  _expect_file_io_error(detail, <read>, EBADF);
}


static void file_native_words_and_scan(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  defer file.close();
  EXPECT_INT_EQ(file.putw(1234567), 1234567);
  EXPECT_INT_EQ(file.putw(-7654321), -7654321);
  rewind(file);
  EXPECT_INT_EQ(file.getw(), 1234567);
  EXPECT_INT_EQ(file.getw(), -7654321);
  EXPECT_INT_EQ(file.getw(), EOF);
  EXPECT_TRUE(feof(file));
  rewind(file);
  file.printf("word 17");
  rewind(file);
  char word[8];
  int value = 0;
  EXPECT_INT_EQ(file.scanf("%7s %d", word, &value), 2);
  EXPECT_INT_EQ(strcmp(word, "word"), 0);
  EXPECT_INT_EQ(value, 17);
}

static void file_buffering_modes(void) {
  char storage[BUFSIZ];
  File buffered = tmpfile(), lines = tmpfile(), raw = tmpfile();
  defer if (buffered) buffered.close();
  defer if (lines) lines.close();
  defer if (raw) raw.close();
  if (!EXPECT_NOT_NULL(buffered) || !EXPECT_NOT_NULL(lines) ||
      !EXPECT_NOT_NULL(raw)) return;
  buffered.setbuffer(storage, sizeof storage);
  buffered.puts("borrowed buffer");
  rewind(buffered);
  EXPECT_STR_EQ(buffered.string(), "borrowed buffer");
  EXPECT_INT_EQ(lines.setlinebuf(), 0);
  lines.puts("flushed line\n");
  char bytes[32] = {0};
  EXPECT_INT_EQ(pread(fileno(lines), bytes, 31, 0), 13);
  EXPECT_INT_EQ(strcmp(bytes, "flushed line\n"), 0);
  raw.setbuffer(NULL, 0);
  raw.puts("raw");
  memset(bytes, 0, sizeof bytes);
  EXPECT_INT_EQ(pread(fileno(raw), bytes, 31, 0), 3);
  EXPECT_INT_EQ(strcmp(bytes, "raw"), 0);
}

static void file_write_and_readline(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  file.printf("value %d\n", 42);
  rewind(file);
  String line = file.readline();
  EXPECT_STR_EQ(line, "value 42\n");
  file.close();
}

static void file_string_reads_entire_file(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  fputs("hello\nworld", file);
  rewind(file);
  String data = file.string();
  EXPECT_STR_EQ(data, "hello\nworld");
  file.close();
}

static void file_readblock_reports_short_read_length(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  fputs("short-read-only", file);
  rewind(file);
  String data = file.readblock(40);
  EXPECT_STR_EQ(data, "short-read-only");
  EXPECT_INT_EQ(data.len(), 15);
  file.close();
}


static void file_rejects_invalid_text_boundaries(void) {
  $test.scoped();
  int caught = 0;

  File file = tmpfile();
  EXPECT_NOT_NULL(file);
  try file.readblock(-1);
  catch %(bad-arg *): caught++;
  file.close();

  file = tmpfile();
  EXPECT_NOT_NULL(file);
  char bytes[] = {'\0', 'x', '\n'};
  fwrite(bytes, 1, sizeof(bytes), file);
  rewind(file);
  try file.readline();
  catch %(bad-arg *): caught++;
  file.close();

  EXPECT_INT_EQ(caught, 2);
}


static void file_open_transfers_external_cause(void) {
  $test.scoped();
  const char *path = "/tmp/x2c-file-definitely-missing";
  unlink(path);
  int caught = 0;

  try File.open(path, "r");
  catch %(not-found *detail): {
    caught++;
    EXPECT_TRUE(detail.assoc(<operation>).symbol() == <open>);
    EXPECT_STR_EQ(detail.assoc(<path>).string(), path);
    EXPECT_INT_EQ(detail.assoc(<"errno">).integer(), ENOENT);
  }

  String name = String.new(path);
  try name.open("r");
  catch %(not-found *): caught++;

  try File.fdopen(-1, "r");
  catch %(io-fail *detail): {
    caught++;
    EXPECT_TRUE(detail.assoc(<operation>).symbol() == <fdopen>);
  }

  EXPECT_INT_EQ(caught, 3);
}


static void file_empty_reads_are_canonical(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  EXPECT_NULL(file.readblock(0));
  EXPECT_NULL(file.string());
  file.close();
}


static void file_readline_chunk_boundaries(void) {
  int lengths[] = {511, 512, 513};
  for (int i = 0; i < 3; i++) {
    int length = lengths[i];
    char bytes[513];
    memset(bytes, 'x', length);
    bytes[length - 1] = '\n';
    File file = tmpfile();
    if (!EXPECT_NOT_NULL(file)) return;
    fwrite(bytes, 1, length, file);
    rewind(file);
    String line = file.readline();
    EXPECT_INT_EQ(line.len(), length);
    EXPECT_TRUE(line[length - 1] == '\n');
    EXPECT_NULL(file.readline());
    file.close();
  }
}


static void file_readline_final_line_without_newline(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  char bytes[1400];
  memset(bytes, 'z', sizeof(bytes));
  fwrite(bytes, 1, sizeof(bytes), file);
  rewind(file);
  String line = file.readline();
  EXPECT_INT_EQ(line.len(), sizeof(bytes));
  EXPECT_TRUE(line[0] == 'z');
  EXPECT_TRUE(line[sizeof(bytes) - 1] == 'z');
  EXPECT_NULL(file.readline());
  file.close();
}


static void file_string_consumes_from_current_position(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  fputs("prefix-rest", file);
  file.seek(7, SEEK_SET);
  EXPECT_STR_EQ(file.string(), "rest");
  file.close();
}


static void file_string_reads_pipe(void) {
  File file = File.popen("printf 'hello\\nworld'", "r");
  if (!EXPECT_NOT_NULL(file)) return;
  EXPECT_STR_EQ(file.string(), "hello\nworld");
  EXPECT_INT_EQ(file.pclose(), 0);
}


static void file_string_transfers_on_read_error(void) {
  $test.scoped();
  char path[] = "/tmp/x2c-file-error-XXXXXX";
  int descriptor = mkstemp(path);
  if (!EXPECT_TRUE(descriptor >= 0)) return;
  EXPECT_INT_EQ(write(descriptor, "error", 5), 5);
  EXPECT_INT_EQ(close(descriptor), 0);

  descriptor = open(path, O_WRONLY);
  unlink(path);
  if (!EXPECT_TRUE(descriptor >= 0)) return;
  File file = fdopen(descriptor, "w");
  if (!EXPECT_NOT_NULL(file)) {
    close(descriptor);
    return;
  }
  int caught = 0;
  try file.string();
  catch %(io-fail *detail): {
    caught++;
    _expect_file_read_error(detail);
  }
  EXPECT_TRUE(file.error());
  file.clearerr();
  try file.readblock(1);
  catch %(io-fail *detail): {
    caught++;
    _expect_file_read_error(detail);
  }
  EXPECT_TRUE(file.error());
  EXPECT_INT_EQ(caught, 2);
  file.close();
}


static void file_string_close_closes_on_transfer(void) {
  char path[] = "/tmp/x2c-file-close-error-XXXXXX";
  int descriptor = mkstemp(path);
  if (!EXPECT_TRUE(descriptor >= 0)) return;
  EXPECT_INT_EQ(close(descriptor), 0);

  descriptor = open(path, O_WRONLY);
  unlink(path);
  if (!EXPECT_TRUE(descriptor >= 0)) return;
  File file = fdopen(descriptor, "w");
  if (!EXPECT_NOT_NULL(file)) {
    close(descriptor);
    return;
  }
  int caught = 0;
  try file.string_close();
  catch %(io-fail *): caught = 1;
  EXPECT_TRUE(caught);
  errno = 0;
  EXPECT_INT_EQ(fcntl(descriptor, F_GETFD), -1);
  EXPECT_INT_EQ(errno, EBADF);
}


static void file_raw_line_status_preserves_bytes(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  unsigned char bytes[] = {'a', '\0', 'b', '\n'};
  fwrite(bytes, 1, sizeof(bytes), file);
  rewind(file);
  Block line = Block.new(sizeof(char));
  EXPECT_TRUE(file.readline_into(line) == <data>);
  EXPECT_INT_EQ(line.length, sizeof(bytes));
  EXPECT_TRUE(memcmp(line.bytes, bytes, sizeof(bytes)) == 0);
  EXPECT_TRUE(file.readline_into(line) == <eof>);
  EXPECT_INT_EQ(line.length, 0);
  line.free();
  file.close();
}

static void file_raw_line_unlocks_during_error_cleanup(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  Block line = Block.new(1);
  int descriptor = file.fileno();
  EXPECT_INT_EQ(close(descriptor), 0);
  int caught = 0;
  try file.readline_into(line);
  catch %(io-fail *): caught = 1;
  EXPECT_TRUE(caught);

  FileLockProbe probe = { .file = file };
  pthread_t thread;
  int created = pthread_create(&thread, NULL, _file_lock_probe, &probe);
  EXPECT_INT_EQ(created, 0);
  if (!created) EXPECT_INT_EQ(pthread_join(thread, NULL), 0);
  EXPECT_TRUE(probe.acquired);

  line.free();
  file.close();
}

static void file_raw_reads_transfer_host_failures(void) {
  $test.scoped();
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  Block line = Block.new(sizeof(char));
  int descriptor = file.fileno();
  EXPECT_INT_EQ(close(descriptor), 0);
  int caught = 0;
  try file.readline_into(line);
  catch %(io-fail *detail): {
    caught++;
    _expect_file_read_error(detail);
  }
  EXPECT_TRUE(file.error());
  file.clearerr();
  try file.read_into(line);
  catch %(io-fail *detail): {
    caught++;
    _expect_file_read_error(detail);
  }
  EXPECT_TRUE(file.error());
  EXPECT_INT_EQ(caught, 2);
  line.free();
  file.close();
}


static void file_raw_read_and_write_all(void) {
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  unsigned char bytes[] = {'a', '\0', 'b', '\n', 'c'};
  EXPECT_TRUE(file.write_all(bytes, sizeof(bytes)));
  EXPECT_TRUE(file.write_all(NULL, 0));
  EXPECT_FALSE(file.write_all(NULL, 1));
  rewind(file);
  Block content = Block.new(sizeof(char));
  EXPECT_TRUE(file.read_into(content) == <data>);
  EXPECT_INT_EQ(content.length, sizeof(bytes));
  EXPECT_TRUE(memcmp(content.bytes, bytes, sizeof(bytes)) == 0);
  EXPECT_TRUE(file.read_into(content) == <eof>);
  Block invalid = Block.new(sizeof(long));
  EXPECT_TRUE(file.read_into(invalid) == <error>);
  EXPECT_TRUE(file.readline_into(invalid) == <error>);
  invalid.free();
  content.free();
  file.close();
}


static void file_write_failures_raise_io_error(void) {
  Scope.open();
  defer Scope.close();
  unsigned char byte = 'x';

  File output = tmpfile();
  if (!EXPECT_NOT_NULL(output)) return;
  defer output.close();
  output.setbuf(NULL);
  int descriptor = output.fileno();
  if (!EXPECT_INT_EQ(close(descriptor), 0)) return;
  int caught = 0;
  try output.write_all(&byte, 1);
  catch %(io-fail *detail): {
    caught++;
    _expect_file_io_error(detail, <write>, EBADF);
  }

  File source = tmpfile();
  if (!EXPECT_NOT_NULL(source)) return;
  defer source.close();
  File copy_output = tmpfile();
  if (!EXPECT_NOT_NULL(copy_output)) return;
  defer copy_output.close();
  EXPECT_INT_EQ(fwrite(&byte, 1, 1, source), 1);
  rewind(source);
  copy_output.setbuf(NULL);
  descriptor = copy_output.fileno();
  if (!EXPECT_INT_EQ(close(descriptor), 0)) return;
  size_t copied = 1;
  try source.copy_to(copy_output, copied);
  catch %(io-fail *detail): {
    caught++;
    _expect_file_io_error(detail, <write>, EBADF);
  }
  // The transfer still leaves the completed byte count behind for the catch.
  EXPECT_INT_EQ(copied, 0);
  EXPECT_INT_EQ(caught, 2);
}


static void file_copy_to_reports_progress(void) {
  File source = tmpfile(), output = tmpfile();
  if (!EXPECT_NOT_NULL(source) || !EXPECT_NOT_NULL(output)) return;
  unsigned char bytes[4097];
  for (size_t i = 0; i < sizeof(bytes); i++) bytes[i] = i % 251;
  fwrite(bytes, 1, sizeof(bytes), source);
  rewind(source);
  size_t copied = 0;
  EXPECT_TRUE(source.copy_to(output, copied));
  EXPECT_INT_EQ(copied, sizeof(bytes));
  rewind(output);
  Block content = Block.new(sizeof(char));
  EXPECT_TRUE(output.read_into(content) == <data>);
  EXPECT_INT_EQ(content.length, sizeof(bytes));
  EXPECT_TRUE(memcmp(content.bytes, bytes, sizeof(bytes)) == 0);
  EXPECT_FALSE(source.copy_to(NULL, copied));
  EXPECT_INT_EQ(copied, 0);
  content.free();
  source.close();
  output.close();
}

static void file_iterator_reads_lines(void) {
  $test.scoped();
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  fputs("alpha\nbeta\n", file);
  rewind(file);
  struct Iter lines_storage;
  Iter lines = file.iter(&lines_storage);
  Var first = lines.next();
  EXPECT_STR_EQ(first.string(), "alpha\n");
  Var second = lines.next();
  EXPECT_STR_EQ(second.string(), "beta\n");
  EXPECT_TRUE(lines.next() is void);
  Var exhausted;
  EXPECT_FALSE(lines.try_next(exhausted));
  file.close();
}


static void file_iterator_releases_line_on_transfer(void) {
  $test.scoped();
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  struct Iter lines_storage;
  Iter lines = file.iter(&lines_storage);
  int descriptor = file.fileno();
  EXPECT_INT_EQ(close(descriptor), 0);
  int caught = 0;
  try lines.next();
  catch %(io-fail *): caught = 1;
  EXPECT_TRUE(caught);
  EXPECT_TRUE(lines.state is void);
  file.close();
}


static void file_var_dispatches_existing_methods(void) {
  $test.scoped();
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  fputs("boxed\n", file);
  rewind(file);
  Var boxed = file;

  EXPECT_TRUE(boxed is <file>);
  EXPECT_INT_EQ(boxed.hash(), file.hash());
  EXPECT_TRUE(boxed.repr().startswith("<File:"));
  EXPECT_STR_EQ(boxed.str(), "boxed\n");

  rewind(file);
  struct Iter lines_storage;
  Iter lines = boxed.iter(&lines_storage);
  EXPECT_STR_EQ(lines.next().string(), "boxed\n");
  EXPECT_TRUE(lines.next() is void);

  file.close();
}

static void file_identity_is_handle_based(void) {
  $test.scoped();
  File first = tmpfile(), second = tmpfile();
  if (!EXPECT_NOT_NULL(first) || !EXPECT_NOT_NULL(second)) {
    if (first) first.close();
    if (second) second.close();
    return;
  }
  File alias = first;
  EXPECT_TRUE(first == alias);
  EXPECT_FALSE(first == second);
  EXPECT_INT_EQ(first.hash(), alias.hash());

  Var boxed = first, boxed_alias = alias, boxed_second = second;
  EXPECT_TRUE(boxed == boxed_alias);
  EXPECT_FALSE(boxed == boxed_second);
  EXPECT_INT_EQ(boxed.compare(boxed_alias), 0);
  EXPECT_TRUE(boxed.compare(boxed_second) != 0);
  EXPECT_INT_EQ(boxed.hash(), first.hash());

  File no_file = NULL;
  EXPECT_TRUE(no_file == NULL);
  EXPECT_INT_EQ(no_file.hash(), Var.new(<p48>, NULL).hash());
  Var boxed_null = Var.new(<file>, NULL);
  EXPECT_INT_EQ(boxed_null.compare(boxed_null), 0);
  EXPECT_TRUE(boxed_null.hash() != 0);

  first.close();
  second.close();
}


static void file_write_buffer_and_readline_buffer(void) {
  $test.scoped();
  Buffer out = auto Buffer.new();
  Buffer empty = auto Buffer.new();
  out.write("  alpha\n   tail");

  EXPECT_FALSE(File.write_buffer(NULL, out));
  EXPECT_FALSE(File.write_buffer(NULL, empty));
  EXPECT_FALSE(File.write_buffer(NULL, NULL));

  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  defer file.close();

  PoolStats pool_before = Pool.current().stats();
  EXPECT_TRUE(file.write_buffer(NULL));
  EXPECT_TRUE(file.write_buffer(empty));
  EXPECT_TRUE(file.write_buffer(out));
  rewind(file);

  Buffer line = auto Buffer.new();
  line.write("stale").push();
  EXPECT_TRUE(File.readline_buffer(NULL, line) == <error>);
  EXPECT_TRUE(file.readline_buffer(NULL) == <error>);
  EXPECT_INT_EQ(line.len(), 5);

  EXPECT_TRUE(file.readline_buffer(line) == <data>);
  EXPECT_INT_EQ(line.len(), 8);
  EXPECT_TRUE(memcmp(line.content.bytes, "  alpha\n", 8) == 0);
  EXPECT_INT_EQ(line.pos, 0);
  EXPECT_INT_EQ(line._indent, 0);
  EXPECT_INT_EQ(line.tabstop(), 0);

  EXPECT_TRUE(file.readline_buffer(line) == <data>);
  EXPECT_INT_EQ(line.len(), 7);
  EXPECT_TRUE(memcmp(line.content.bytes, "   tail", 7) == 0);
  EXPECT_INT_EQ(line.pos, 7);
  EXPECT_INT_EQ(line._indent, 3);

  EXPECT_TRUE(file.readline_buffer(line) == <eof>);
  EXPECT_INT_EQ(line.len(), 0);
  EXPECT_INT_EQ(line.pos, 0);
  EXPECT_INT_EQ(line._indent, 0);
  EXPECT_INT_EQ(
    Pool.current().stats().allocation_calls, pool_before.allocation_calls);

  File closed = tmpfile();
  if (!EXPECT_NOT_NULL(closed)) return;
  defer closed.close();
  closed.setbuf(NULL);
  EXPECT_INT_EQ(close(closed.fileno()), 0);
  int caught = 0;
  try closed.write_buffer(out);
  catch %(io-fail *detail): {
    caught++;
    _expect_file_io_error(detail, <write>, EBADF);
  }
  EXPECT_INT_EQ(caught, 1);
}

static void file_readline_buffer_and_into_chunk_boundaries(void) {
  $test.scoped();
  int lengths[] = {1023, 1024, 1025, 2048, 2500};
  char bytes[2500];
  Buffer buf = auto Buffer.new();
  Block raw = auto Block.new(sizeof(char));
  PoolStats pool_before = Pool.current().stats();

  for (int i = 0; i < 5; i++) {
    int length = lengths[i];
    for (int newline = 0; newline <= 1; newline++) {
      memset(bytes, 'k', length);
      if (newline) bytes[length - 1] = '\n';
      else { bytes[0] = ' '; bytes[1] = ' '; }
      File file = tmpfile();
      if (!EXPECT_NOT_NULL(file)) return;
      defer file.close();
      fwrite(bytes, 1, length, file);

      rewind(file);
      EXPECT_TRUE(file.readline_buffer(buf) == <data>);
      EXPECT_INT_EQ(buf.len(), length);
      EXPECT_TRUE(memcmp(buf.content.bytes, bytes, length) == 0);
      EXPECT_INT_EQ(buf.pos, newline ? 0 : length);
      EXPECT_INT_EQ(buf._indent, newline ? 0 : 2);
      EXPECT_TRUE(file.readline_buffer(buf) == <eof>);

      rewind(file);
      EXPECT_TRUE(file.readline_into(raw) == <data>);
      EXPECT_INT_EQ(raw.length, length);
      EXPECT_TRUE(memcmp(raw.bytes, bytes, length) == 0);
      EXPECT_TRUE(file.readline_into(raw) == <eof>);
    }
  }
  EXPECT_INT_EQ(
    Pool.current().stats().allocation_calls, pool_before.allocation_calls);
}

static void file_readline_buffer_unlocks_on_nul_and_io_fail(void) {
  $test.scoped();
  Buffer line = auto Buffer.new();

  File nul_file = tmpfile();
  if (!EXPECT_NOT_NULL(nul_file)) return;
  defer nul_file.close();
  char payload[1200];
  memset(payload, 'a', sizeof(payload));
  payload[1100] = '\0';
  payload[1199] = '\n';
  fwrite(payload, 1, sizeof(payload), nul_file);
  rewind(nul_file);

  int caught = 0;
  try nul_file.readline_buffer(line);
  catch %(bad-arg (operation "File.readline_buffer")
          (reason "embedded NUL")): caught++;
  EXPECT_INT_EQ(caught, 1);
  EXPECT_INT_EQ(line.len(), 0);
  EXPECT_INT_EQ(line.pos, 0);
  EXPECT_INT_EQ(line._indent, 0);

  FileLockProbe nul_probe = { .file = nul_file };
  pthread_t thread;
  int created = pthread_create(&thread, NULL, _file_lock_probe, &nul_probe);
  EXPECT_INT_EQ(created, 0);
  if (!created) EXPECT_INT_EQ(pthread_join(thread, NULL), 0);
  EXPECT_TRUE(nul_probe.acquired);

  File bad_file = tmpfile();
  if (!EXPECT_NOT_NULL(bad_file)) return;
  defer bad_file.close();
  EXPECT_INT_EQ(close(bad_file.fileno()), 0);
  try bad_file.readline_buffer(line);
  catch %(io-fail *detail): {
    caught++;
    _expect_file_read_error(detail);
  }
  EXPECT_INT_EQ(caught, 2);

  FileLockProbe io_probe = { .file = bad_file };
  created = pthread_create(&thread, NULL, _file_lock_probe, &io_probe);
  EXPECT_INT_EQ(created, 0);
  if (!created) EXPECT_INT_EQ(pthread_join(thread, NULL), 0);
  EXPECT_TRUE(io_probe.acquired);
}

static void file_foreach_buffer_reuses_and_cleans_up(void) {
  $test.scoped();
  File file = tmpfile();
  if (!EXPECT_NOT_NULL(file)) return;
  defer file.close();
  char wide[1300];
  memset(wide, 'w', sizeof(wide));
  wide[sizeof(wide) - 1] = '\n';
  fputs("first\n", file);
  fwrite(wide, 1, sizeof(wide), file);
  fputs("last", file);
  rewind(file);

  ScopeStats scope_before = Scope.stats();
  PoolStats pool_before = Pool.current().stats();
  Buffer reused = NULL;
  int count = 0;
  foreach (Buffer line in file) {
    if (!reused) reused = line;
    else EXPECT_PTR_EQ(line, reused);
    if (count == 0) {
      EXPECT_INT_EQ(line.len(), 6);
      EXPECT_TRUE(memcmp(line.content.bytes, "first\n", 6) == 0);
    }
    else if (count == 1) {
      EXPECT_INT_EQ(line.len(), sizeof(wide));
      EXPECT_TRUE(memcmp(line.content.bytes, wide, sizeof(wide)) == 0);
    }
    else if (count == 2) {
      EXPECT_INT_EQ(line.len(), 4);
      EXPECT_TRUE(memcmp(line.content.bytes, "last", 4) == 0);
    }
    count++;
  }
  EXPECT_INT_EQ(count, 3);
  EXPECT_INT_EQ(Scope.stats().live_allocations, scope_before.live_allocations);
  EXPECT_INT_EQ(
    Pool.current().stats().allocation_calls, pool_before.allocation_calls);

  int empty = 0;
  foreach (Buffer line in (File) NULL) empty++;
  EXPECT_INT_EQ(empty, 0);
  EXPECT_INT_EQ(Scope.stats().live_allocations, scope_before.live_allocations);

  File nul_file = tmpfile();
  if (!EXPECT_NOT_NULL(nul_file)) return;
  defer nul_file.close();
  char bad[] = {'x', '\0', 'y', '\n'};
  fwrite(bad, 1, sizeof(bad), nul_file);
  rewind(nul_file);
  int caught = 0, cursor = 0;
  Buffer held = NULL;
  ScopeStats before_nul = Scope.stats();
  try while (Buffer.try_next(nul_file, cursor, held)) { }
  catch %(bad-arg *): caught++;
  EXPECT_INT_EQ(caught, 1);
  EXPECT_NULL(held);
  EXPECT_INT_EQ(cursor, -1);
  EXPECT_TRUE(Scope.stats().free_calls > before_nul.free_calls);

  File broken = tmpfile();
  if (!EXPECT_NOT_NULL(broken)) return;
  defer broken.close();
  EXPECT_INT_EQ(close(broken.fileno()), 0);
  cursor = 0;
  held = NULL;
  ScopeStats before_io = Scope.stats();
  try while (Buffer.try_next(broken, cursor, held)) { }
  catch %(io-fail *): caught++;
  EXPECT_INT_EQ(caught, 2);
  EXPECT_NULL(held);
  EXPECT_INT_EQ(cursor, -1);
  EXPECT_TRUE(Scope.stats().free_calls > before_io.free_calls);
}

void file_suite(void) {
  $test.run(file_native_words_and_scan);
  $test.run(file_buffering_modes);
  $test.run(file_write_and_readline);
  $test.run(file_string_reads_entire_file);
  $test.run(file_readblock_reports_short_read_length);
  $test.run(file_rejects_invalid_text_boundaries);
  $test.run(file_open_transfers_external_cause);
  $test.run(file_empty_reads_are_canonical);
  $test.run(file_readline_chunk_boundaries);
  $test.run(file_readline_final_line_without_newline);
  $test.run(file_string_consumes_from_current_position);
  $test.run(file_string_reads_pipe);
  $test.run(file_string_transfers_on_read_error);
  $test.run(file_string_close_closes_on_transfer);
  $test.run(file_raw_line_status_preserves_bytes);
  $test.run(file_raw_line_unlocks_during_error_cleanup);
  $test.run(file_raw_reads_transfer_host_failures);
  $test.run(file_raw_read_and_write_all);
  $test.run(file_write_failures_raise_io_error);
  $test.run(file_copy_to_reports_progress);
  $test.run(file_iterator_reads_lines);
  $test.run(file_iterator_releases_line_on_transfer);
  $test.run(file_var_dispatches_existing_methods);
  $test.run(file_identity_is_handle_based);
  $test.run(file_write_buffer_and_readline_buffer);
  $test.run(file_readline_buffer_and_into_chunk_boundaries);
  $test.run(file_readline_buffer_unlocks_on_nul_and_io_fail);
  $test.run(file_foreach_buffer_reuses_and_cleans_up);
}
