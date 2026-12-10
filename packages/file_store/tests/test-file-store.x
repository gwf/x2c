#include "path.x"
#include "process.x"
import "file_store" with FileStore, FileStoreOptions, FileOp, FileResult, FileVersion;
#include "test-support.x"
#include "../../../unittest/test-macros.x"
#include <sys/stat.h>
#include <unistd.h>
#include <sys/wait.h>

const char *fixture_backend(void);
void fixture_pause(void);
void fixture_cleanup(const char *space);
void fixture_finish(int result);
static Symbol backend;

static FileOp wait_for(FileOp operation) {
  int attempts = 0;
  while (operation.poll() == <pending>) {
    if (++attempts > 10000) raise %(bad-state (reason "storage operation timed out"));
    fixture_pause();
  }
  return operation;
}

static FileStore open_store(String location) {
  FileOp opening = auto wait_for(FileStore.open((FileStoreOptions){backend, location}));
  const FileResult *result = opening.result();
  if (result.status != <ok>)
    raise %(io-fail (status $(result.status)) (reason $(String.new(result.diagnostic))));
  return opening.take_store();
}

static Path workspace(void) => Path.temp_dir();
static void cleanup(Path directory) { fixture_cleanup(directory); directory.remove_tree(); }

static void restore_env(String key, String value) {
  if (value) setenv(key, value, 1);
  else unsetenv(key);
}

static void check_linux_fallback(Path root, String app_id) {
  setenv("XDG_CONFIG_HOME", "relative", 1);
  FileOp fallback = auto FileStore.preferences(app_id);
  EXPECT_TRUE(fallback.result().status == <ok>);
  EXPECT_TRUE(root.join(".config", app_id).is_dir());
}

static void preferences_by_app_id(void) {
  Path root = workspace();
  defer root.remove_tree();
  String saved_home = Env.get("HOME"), saved_xdg = Env.get("XDG_CONFIG_HOME");
  defer restore_env("HOME", saved_home);
  defer restore_env("XDG_CONFIG_HOME", saved_xdg);
  Path xdg = root.join("custom", "config");
  setenv("HOME", root, 1);
  setenv("XDG_CONFIG_HOME", xdg, 1);
  String app_id = %"org.example.$(root.basename())";
  defer fixture_cleanup(app_id);
  FileOp invalid = auto FileStore.preferences("../escape");
  EXPECT_TRUE(invalid.result().status == <invalid>);
  FileOp opening = auto wait_for(FileStore.preferences(app_id));
  EXPECT_TRUE(opening.result().status == <ok>);
  FileStore store = auto opening.take_store();
  FileOp created = auto wait_for(store.create("settings.json", "{}", 2));
  EXPECT_TRUE(created.result().status == <ok>);
  Path location = app_id;
#if defined(__APPLE__) && !defined(__EMSCRIPTEN__)
  location = root.join("Library", "Application Support", app_id);
#elif defined(__linux__) && !defined(__EMSCRIPTEN__)
  location = xdg.join(app_id);
#endif
  FileStore reopened = auto open_store(location);
  FileOp read = auto wait_for(reopened.read("settings.json", 2));
  EXPECT_TRUE(read.result().status == <ok>);
  EXPECT_TRUE(!memcmp(read.result().bytes, "{}", 2));
#if defined(__linux__) && !defined(__EMSCRIPTEN__)
  check_linux_fallback(root, app_id);
#endif
}

static void binary_empty_and_limit(void) {
  Path directory = workspace();
  defer cleanup(directory);
  FileStore store = auto open_store(directory);
  const unsigned char bytes[] = {0, 0xff, 'x', 0, 0x7f};
  FileOp created = auto wait_for(store.create("binary.md", bytes, sizeof bytes));
  EXPECT_TRUE(created.result().status == <ok>);
  EXPECT_INT_EQ(created.result().length, sizeof bytes);
  FileOp reading = auto wait_for(store.read("binary.md", sizeof bytes));
  EXPECT_TRUE(reading.result().status == <ok>);
  EXPECT_INT_EQ(reading.result().length, sizeof bytes);
  EXPECT_TRUE(!memcmp(reading.result().bytes, bytes, sizeof bytes));
  FileOp limited = auto wait_for(store.read("binary.md", sizeof bytes - 1));
  EXPECT_TRUE(limited.result().status == <large>);
  EXPECT_NULL(limited.result().bytes);
  EXPECT_NULL(limited.result().version);
  FileOp empty = auto wait_for(store.create("empty.md", NULL, 0));
  EXPECT_TRUE(empty.result().status == <ok>);
  FileOp zero = auto wait_for(store.read("empty.md", 0));
  EXPECT_TRUE(zero.result().status == <ok>);
  EXPECT_INT_EQ(zero.result().length, 0);
  EXPECT_NOT_NULL(zero.result().version);
  FileOp listing = auto wait_for(store.list());
  EXPECT_TRUE(listing.result().status == <ok>);
  EXPECT_INT_EQ(listing.result().count, 2);
  Array names = listing.names();
  EXPECT_TRUE(names.contains("binary.md"));
  EXPECT_TRUE(names.contains("empty.md"));
}

static void conditional_save_and_snapshot(void) {
  Path directory = workspace();
  defer cleanup(directory);
  FileStore store = auto open_store(directory);
  auto FileOp created = wait_for(store.create("notes.md", "base", 4));
  EXPECT_TRUE(created.result().status == <ok>);
  auto FileVersion original = created.result().version.copy();
  FileVersion stale = auto original.copy();
  created = created.close();
  char changed[] = "next";
  FileOp writing = auto store.replace("notes.md", original, changed, 4);
  original = original.close();
  memset(changed, '!', 4);
  wait_for(writing);
  EXPECT_TRUE(writing.result().status == <ok>);
  EXPECT_NOT_NULL(writing.result().version);
  FileOp reading = auto wait_for(store.read("notes.md", 16));
  EXPECT_TRUE(reading.result().status == <ok>);
  EXPECT_TRUE(!memcmp(reading.result().bytes, "next", 4));
  FileOp conflict = auto wait_for(store.replace("notes.md", stale, "lost", 4));
  EXPECT_TRUE(conflict.result().status == <conflict>);
  EXPECT_NULL(conflict.result().version);
  FileOp still = auto wait_for(store.read("notes.md", 16));
  EXPECT_TRUE(!memcmp(still.result().bytes, "next", 4));
  FileOp duplicate = auto wait_for(store.create("notes.md", "lost", 4));
  EXPECT_TRUE(duplicate.result().status == <conflict>);
}

static void resources_survive_scopes(void) {
  Path directory = workspace();
  defer cleanup(directory);
  auto FileStore store = NULL;
  auto FileVersion version = NULL;
  auto FileOp reading = NULL;
  auto {
    store = open_store(directory);
    FileOp created = auto wait_for(store.create("scope.md", "scope", 5));
    version = created.result().version.copy();
    reading = wait_for(store.read("scope.md", 16));
  }
  EXPECT_TRUE(reading.result().status == <ok>);
  EXPECT_TRUE(!memcmp(reading.result().bytes, "scope", 5));
  FileOp changed = auto wait_for(store.replace("scope.md", version, "new", 3));
  EXPECT_TRUE(changed.result().status == <ok>);
  EXPECT_INT_EQ(changed.result().length, 3);
  FileOp listed = auto wait_for(store.list());
  auto { Array names = listed.names(); EXPECT_INT_EQ(names.len(), 1); }
  EXPECT_INT_EQ(listed.result().count, 1);
}

// Keep synchronous Error checks separate from JSPI suspension sites.
static void expect_transferred(FileOp opening) {
  bool caught = false;
  try opening.take_store();
  catch %(bad-state *detail): caught = true;
  EXPECT_TRUE(caught);
}

static void expect_unopened(void) {
  FileStore empty = auto FileStore.new();
  bool caught = false;
  try empty.list();
  catch %(bad-arg *detail): caught = true;
  EXPECT_TRUE(caught);
}

static void names_absence_and_transfer(void) {
  Path directory = workspace();
  defer cleanup(directory);
  FileOp opening = auto wait_for(FileStore.open((FileStoreOptions){backend, directory}));
  FileStore store = auto opening.take_store();
  EXPECT_NULL(opening.result().store);
  expect_transferred(opening);
  FileOp missing = auto wait_for(store.read("missing.md", 16));
  EXPECT_TRUE(missing.result().status == <not-found>);
  EXPECT_NULL(missing.result().version);
  FileOp invalid = auto store.create("../outside.md", "bad", 3);
  EXPECT_TRUE(invalid.result().status == <invalid>);
  FileOp blank = auto store.read("", 16);
  EXPECT_TRUE(blank.result().status == <invalid>);
  FileOp creating = auto wait_for(store.create("file.md", "one", 3));
  FileOp other = auto wait_for(store.replace("other.md", creating.result().version, "bad", 3));
  EXPECT_TRUE(other.result().status == <conflict>);
  FileOp list = auto wait_for(store.list());
  EXPECT_INT_EQ(list.result().count, 1);
  expect_unopened();
}

static void store_can_close_with_pending_operation(void) {
  Path directory = workspace();
  defer cleanup(directory);
  auto FileStore store = open_store(directory);
  FileOp writing = auto store.create("pending.md", "saved", 5);
  store = store.close();
  wait_for(writing);
  EXPECT_TRUE(writing.result().status == <ok>);
  FileStore reopened = auto open_store(directory);
  FileOp reading = auto wait_for(reopened.read("pending.md", 16));
  EXPECT_TRUE(reading.result().status == <ok>);
  EXPECT_TRUE(!memcmp(reading.result().bytes, "saved", 5));
}

static void abandoned_operation_finishes(void) {
  Path directory = workspace();
  defer cleanup(directory);
  auto FileStore store = open_store(directory);
  auto FileOp writing = store.create("abandoned.md", "kept", 4);
  writing = writing.close();
  store = store.close();
  FileStore reopened = auto open_store(directory);
  bool found = false;
  for (int attempt = 0; attempt < 1000 && !found; attempt++) {
    FileOp reading = auto wait_for(reopened.read("abandoned.md", 16));
    if (reading.result().status == <ok>) {
      EXPECT_TRUE(!memcmp(reading.result().bytes, "kept", 4));
      found = true;
    } else fixture_pause();
  }
  EXPECT_TRUE(found);
  fixture_pause();
}

static void native_links_and_modes(void) {
  Path directory = workspace();
  defer cleanup(directory);
  FileStore store = auto open_store(directory);
  FileOp created = auto store.create("mode.md", "old", 3);
  EXPECT_TRUE(created.result().status == <ok>);
  Path path = directory.join("mode.md");
  EXPECT_INT_EQ(chmod(path, 0440), 0);
  FileOp saved = auto store.replace("mode.md", created.result().version, "new", 3);
  EXPECT_TRUE(saved.result().status == <ok>);
  struct stat info;
  EXPECT_INT_EQ(stat(path, &info), 0);
  EXPECT_INT_EQ(info.st_mode & 0777, 0440);
  EXPECT_INT_EQ(symlink(path, directory.join("link.md")), 0);
  FileOp linked = auto store.read("link.md", 16);
  EXPECT_TRUE(linked.result().status == <unavail>);
  EXPECT_INT_EQ(link(path, directory.join("hard.md")), 0);
  FileOp hard = auto store.read("mode.md", 16);
  EXPECT_TRUE(hard.result().status == <unavail>);
  directory.join("bad\\name.md").write_text("unsupported");
  FileOp listing = auto store.list();
  EXPECT_TRUE(listing.result().status == <unavail>);
}

static pid_t competing_save(FileStore store, FileVersion expected, int ready, char content) {
  pid_t child = fork();
  if (child != 0) return child;
  char go;
  if (read(ready, &go, 1) != 1) _exit(3);
  FileOp writing = store.replace("shared.md", expected, &content, 1);
  Symbol status = writing.result().status;
  _exit(status == <ok> ? 0 : status == <conflict> ? 1 : 2);
}

static void native_process_conflict(void) {
  Path directory = workspace();
  defer cleanup(directory);
  FileStore store = auto open_store(directory);
  FileOp created = auto store.create("shared.md", "0", 1);
  int barrier[2];
  EXPECT_INT_EQ(pipe(barrier), 0);
  defer close(barrier[0]);
  defer close(barrier[1]);
  pid_t first = competing_save(store, created.result().version, barrier[0], 'a');
  pid_t second = competing_save(store, created.result().version, barrier[0], 'b');
  if (first < 0 || second < 0) raise %(io-fail (reason "fork failed"));
  EXPECT_INT_EQ(write(barrier[1], "go", 2), 2);
  int one, two;
  EXPECT_INT_EQ(waitpid(first, &one, 0), first);
  EXPECT_INT_EQ(waitpid(second, &two, 0), second);
  EXPECT_TRUE(WIFEXITED(one) && WIFEXITED(two));
  EXPECT_TRUE((WEXITSTATUS(one) == 0 && WEXITSTATUS(two) == 1) ||
    (WEXITSTATUS(one) == 1 && WEXITSTATUS(two) == 0));
  FileOp reading = auto store.read("shared.md", 1);
  EXPECT_TRUE(reading.result().status == <ok>);
  EXPECT_TRUE(((const char *)reading.result().bytes)[0] == 'a' ||
    ((const char *)reading.result().bytes)[0] == 'b');
}

int main(void) {
  backend = Symbol.new(fixture_backend());
  TestHarness_begin();
  $test.run(preferences_by_app_id);
  $test.run(binary_empty_and_limit);
  $test.run(conditional_save_and_snapshot);
  $test.run(resources_survive_scopes);
  $test.run(names_absence_and_transfer);
  $test.run(store_can_close_with_pending_operation);
  $test.run(abandoned_operation_finishes);
  if (backend == <directory>) {
    $test.run(native_links_and_modes);
    $test.run(native_process_conflict);
  }
  int result = TestHarness_finish();
  fixture_finish(result);
  return result;
}
