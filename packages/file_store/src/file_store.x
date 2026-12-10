/* Named byte files with conditional saves on disk or in browser storage. */
#include "x2c.x"
#include "digest.x"
#include "encoding.x"
#include "path.x"
#include "process.x"
#include "file-store-platform.h"

class FileStore struct {
  Symbol backend;
  const char *location;
  struct file_store_directory *directory;
} *;

class FileVersion struct {
  Symbol backend;
  const char *identity, *name, *token;
  size_t length;
} *;

typedef struct FileStoreOptions {
  Symbol backend;
  String location;
} FileStoreOptions;

typedef struct FileResult {
  Symbol kind, status, durability;
  const char *diagnostic;
  FileStore store;
  FileVersion version;
  const void *bytes;
  size_t length, count;
} FileResult;

class FileOp struct {
  Symbol kind;
  bool done, abandoned;
  size_t written_length;
  FileResult view;
  FileStore opened_store;
  FileVersion version;
  file_store_result storage;
} *;

// Resource construction is performed by the store operations below.
FileStore FileStore.new(void) => FileStore.alloc();
$region.effect(FileStore.new, %(summary 0 ()));
FileVersion FileVersion.new(void) => FileVersion.alloc();
$region.effect(FileVersion.new, %(summary 0 ()));
FileOp FileOp.new(void) => FileOp.alloc();
$region.effect(FileOp.new, %(summary 0 ()));

// Stores

/** Opens an existing absolute directory or a browser namespace. Results and
    diagnostics belong to the returned operation. take_store transfers the
    successful store. The browser initializes its IndexedDB schema.
*/
FileOp FileStore.open(FileStoreOptions options) {
  if (options.backend != <directory> && options.backend != <browser>)
    raise %(bad-arg (operation "FileStore.open") (backend $(options.backend)));
  return _open(options, false);
}
$region.effect(FileStore.open, %(summary 0 ()));

/** Opens this application's settings directory or browser database. The app
    ID is one filename component. Missing native directories are created.
    Completion and store ownership follow FileStore.open.
*/
FileOp FileStore.preferences(String app_id) {
  if (!_name(app_id))
    return _open_failure("invalid", "The app ID must be one UTF-8 filename component.");
#ifdef __EMSCRIPTEN__
  return FileStore.open((FileStoreOptions){<browser>, app_id});
#elif defined(__APPLE__) || defined(__linux__)
  Path base = NULL;
#ifdef __linux__
  base = Env.get("XDG_CONFIG_HOME");
#endif
  if (!base || base[0] != '/') {
    Path home = Env.get("HOME");
    if (!home || home[0] != '/')
      return _open_failure("unavail", "No absolute user preferences location is available.");
#ifdef __APPLE__
    base = home.join("Library", "Application Support");
#else
    base = home.join(".config");
#endif
  }
  return _open((FileStoreOptions){<directory>, base.join(app_id)}, true);
#else
  return _open_failure("unavail", "Application preferences are unavailable on this platform.");
#endif
}
$region.effect(FileStore.preferences, %(summary 0 ()));

static FileOp _open_failure(String status, String message) {
  FileOp operation = _operation(<open>, NULL, NULL);
  _reject(operation, status, message);
  return operation;
}

static FileOp _open(FileStoreOptions options, bool create_directory) {
  auto FileOp operation = _operation(<open>, NULL, NULL);
  operation.opened_store = FileStore.new();
  operation.opened_store.backend = options.backend;
  if (!_location(options.location))
    _reject(operation, "invalid", "A nonempty UTF-8 storage location is required.");
  else if (options.backend == <directory>) {
    operation.opened_store.directory = file_store_directory_open(options.location, create_directory, &operation.storage);
    if (operation.opened_store.directory)
      operation.opened_store.location = file_store_directory_location(operation.opened_store.directory);
    _completed(operation);
  } else {
    operation.opened_store.location = _own(options.location);
    operation.done = false;
    file_store_browser_submit(&operation.storage, "open", operation.opened_store.location,
      NULL, NULL, NULL, 0, 0);
  }
  FileOp result = operation;
  operation = NULL;
  return result;
}

/** Lists regular supported files. names() copies the completed listing into
    the caller's Scope. Directories and symbolic links are excluded on disk.
*/
FileOp FileStore.list(FileStore store) {
  _store(store);
  auto FileOp operation = _operation(<list>, store, NULL);
  if (store.backend == <directory>) {
    file_store_directory_list(store.directory, &operation.storage);
    _completed(operation);
  } else {
    operation.done = false;
    file_store_browser_submit(&operation.storage, "list", store.location,
      NULL, NULL, NULL, 0, 0);
  }
  FileOp result = operation;
  operation = NULL;
  return result;
}
$region.effect(FileStore.list, %(summary 0 ()));

/** Reads one file and its version. limit bounds content allocation. Successful
    zero-length reads return length zero. bytes/version are borrowed from the
    operation, and remain valid until its close. Copy a version to retain it.
*/
FileOp FileStore.read(FileStore store, String name, size_t limit) {
  _store(store);
  auto FileOp operation = _operation(<read>, store, name);
  if (!_name(name))
    _reject(operation, "invalid", "The name must be one UTF-8 filename component.");
  else if (store.backend == <directory>) {
    file_store_directory_read(store.directory, name, limit, &operation.storage);
    if (!strcmp(operation.storage.status, "ok"))
      file_store_result_token(&operation.storage,
        _digest(operation.storage.bytes, operation.storage.length));
    _completed(operation);
  } else {
    operation.done = false;
    file_store_browser_submit(&operation.storage, "read", store.location,
      name, NULL, NULL, 0, limit);
  }
  FileOp result = operation;
  operation = NULL;
  return result;
}
$region.effect(FileStore.read, %(summary 0 ()));

/** Creates only if the destination is absent at commit. Asynchronous writes
    capture their input before return. Native operations consume it during
    this call. The returned version describes the acknowledged bytes.
*/
FileOp FileStore.create(FileStore store, String name, const void *bytes, size_t length) =>
  _write(store, name, NULL, bytes, length);
$region.effect(FileStore.create, %(summary 0 ()));

/** Replaces only the exact store/name version supplied. Copying a version
    preserves its token. Closing the expected version after submission is safe.
    Native conditional writes coordinate cooperating users by directory lock.
*/
FileOp FileStore.replace(FileStore store, String name, FileVersion expected,
                        const void *bytes, size_t length) {
  if (!expected || !expected.token)
    raise %(bad-arg (operation "FileStore.replace") (reason "a file version is required"));
  return _write(store, name, expected, bytes, length);
}
$region.effect(FileStore.replace, %(summary 0 ()));

/** Releases a store. Pending browser operations captured their own resources
    and can finish after this handle closes. Returns NULL and accepts NULL.
*/
FileStore FileStore.close(FileStore store) {
  if (!store) return NULL;
  if (store.directory) file_store_directory_close(store.directory);
  else free((void *)store.location);
  free(store);
  return NULL;
}
$region.effect(FileStore.close, %(free));

FileStore FileStore.alloc(void) => _allocate(sizeof(struct FileStore));
$region.effect(FileStore.alloc, %(summary 0 ()));
void FileStore.free(FileStore store) { store.close(); }
$region.effect(FileStore.free, %(free));

// Operation results

/** Observes completion without allocating, blocking, or submitting work. */
Symbol FileOp.poll(FileOp operation) {
  if (!operation) raise %(bad-arg (operation "FileOp.poll"));
  return operation.done ? <done> : <pending>;
}
$region.effect(FileOp.poll, %(summary 0 ()));

/** Borrows a completed result. File failures are status symbols. Pending
    access raises <bad-state>. Request-object allocation can raise <alloc-fail>.
*/
const FileResult *FileOp.result(FileOp operation) {
  if (operation.poll() != <done>) raise %(bad-state (operation "FileOp.result"));
  return &operation.view;
}
$region.effect(FileOp.result, %(summary 0 ((0 return))));

/** Copies a successful listing's names into ordinary caller-Scope strings. */
Array FileOp.names(FileOp operation) {
  const FileResult *result = operation.result();
  if (result.kind != <list> || result.status != <ok>)
    raise %(bad-state (operation "FileOp.names"));
  Array names = [];
  for (size_t i = 0; i < operation.storage.count; i++)
    names.push(String.new(operation.storage.names[i]));
  return names;
}
$region.effect(FileOp.names, %(summary 1 ()));

/** Transfers the opened store once. Other result values remain borrowed. */
FileStore FileOp.take_store(FileOp operation) {
  const FileResult *result = operation.result();
  if (result.kind != <open> || result.status != <ok> || !operation.opened_store)
    raise %(bad-state (operation "FileOp.take_store"));
  FileStore store = operation.opened_store;
  operation.opened_store = NULL;
  operation.view.store = NULL;
  return store;
}
$region.effect(FileOp.take_store, %(summary 0 ()));

/** Releases caller interest. Pending operations can still commit. The backend
    retains the operation until its single completion, then releases it.
    Returns NULL and accepts NULL. A closed handle cannot be used again.
*/
FileOp FileOp.close(FileOp operation) {
  if (!operation) return NULL;
  if (operation.done) _dispose(operation);
  else operation.abandoned = true;
  return NULL;
}
$region.effect(FileOp.close, %(free));

FileOp FileOp.alloc(void) {
  FileOp operation = _allocate(sizeof(struct FileOp));
  operation.done = true;
  operation.view.status = <invalid>;
  operation.view.durability = <unknown>;
  operation.view.diagnostic = "The operation has not been submitted.";
  return operation;
}
$region.effect(FileOp.alloc, %(summary 0 ()));
void FileOp.free(FileOp operation) { operation.close(); }
$region.effect(FileOp.free, %(free));

// Versions

/** Owns an independent version, valid after the source operation closes. */
FileVersion FileVersion.copy(FileVersion version) {
  if (!version || !version.token) raise %(bad-arg (operation "FileVersion.copy"));
  auto FileVersion copy = FileVersion.new();
  copy.backend = version.backend;
  copy.length = version.length;
  copy.identity = _own(version.identity);
  copy.name = _own(version.name);
  copy.token = _own(version.token);
  FileVersion result = copy;
  copy = NULL;
  return result;
}
$region.effect(FileVersion.copy, %(summary 0 ()));

FileVersion FileVersion.close(FileVersion version) {
  if (!version) return NULL;
  free((void *)version.identity);
  free((void *)version.name);
  free((void *)version.token);
  free(version);
  return NULL;
}
$region.effect(FileVersion.close, %(free));

FileVersion FileVersion.alloc(void) => _allocate(sizeof(struct FileVersion));
$region.effect(FileVersion.alloc, %(summary 0 ()));
void FileVersion.free(FileVersion version) { version.close(); }
$region.effect(FileVersion.free, %(free));

// Request construction and native writes

static FileOp _operation(Symbol kind, FileStore store, String name) {
  auto FileOp operation = FileOp.new();
  operation.kind = kind;
  operation.storage.user = operation;
  operation.storage.complete = _completed;
  if (kind == <read> || kind == <create> || kind == <replace>) {
    operation.version = FileVersion.new();
    operation.version.backend = store.backend;
    operation.version.identity = _own(_identity(store));
    operation.version.name = _own(name ? name : "");
  }
  FileOp result = operation;
  operation = NULL;
  return result;
}

static FileOp _write(FileStore store, String name, FileVersion expected,
                     const void *bytes, size_t length) {
  _store(store);
  auto FileOp operation = _operation(expected ? <replace> : <create>, store, name);
  operation.written_length = length;
  if (!_name(name) || (!bytes && length))
    _reject(operation, "invalid", "A filename and valid content range are required.");
  else if (expected && !_matches(expected, store, name))
    _reject(operation, "conflict", "The version belongs to another store or filename.");
  else if (store.backend == <directory>) {
    _native_write(operation, store, name, expected, bytes, length);
    _completed(operation);
  }
  else {
    operation.done = false;
    file_store_browser_submit(&operation.storage, expected ? "replace" : "create",
      store.location, name, expected ? expected.token : NULL, bytes, length, 0);
  }
  FileOp result = operation;
  operation = NULL;
  return result;
}

static void _native_write(FileOp operation, FileStore store, String name,
                          FileVersion expected, const void *bytes, size_t length) {
  struct file_store_transaction *transaction = file_store_directory_begin(
    store.directory, name, expected != NULL, expected ? expected.length : 0, &operation.storage);
  if (!transaction) return;
  defer file_store_transaction_close(transaction);
  if (expected && strcmp(expected.token,
      _digest(operation.storage.bytes, operation.storage.length))) {
    file_store_result_set(&operation.storage, "conflict", "The destination changed since it was read.");
    return;
  }
  free(operation.storage.bytes);
  operation.storage.bytes = NULL;
  operation.storage.length = 0;
  if (!file_store_result_token(&operation.storage, _digest(bytes, length))) return;
  file_store_transaction_commit(transaction, bytes, length, &operation.storage);
}

static String _digest(const void *bytes, size_t length) {
  if (!length) return String.sha256(NULL);
  File stream = fmemopen((void *)bytes, length, "rb");
  if (!stream) raise %(alloc-fail (operation "FileStore.digest"));
  defer stream.close();
  return stream.sha256();
}

static bool _matches(FileVersion version, FileStore store, String name) =>
  version.backend == store.backend && !strcmp(version.identity, _identity(store)) &&
  !strcmp(version.name, name);

static const char *_identity(FileStore store) => store.directory
  ? file_store_directory_identity(store.directory) : store.location;

static void _store(FileStore store) {
  if (!store || (!store.directory && !store.location))
    raise %(bad-arg (operation "FileStore") (reason "an opened store is required"));
}

static bool _location(String location) => location && *location && location.is_utf8();

static bool _name(String name) => _location(name) && strcmp(name, ".") &&
  strcmp(name, "..") && !strchr(name, '/') && !strchr(name, '\\');

// Completion runs on the application thread and performs no allocations.
static void _completed(void *user) {
  FileOp operation = user;
  operation.done = true;
  if (operation.abandoned) { _dispose(operation); return; }
  operation.view = (FileResult){
    .kind = operation.kind,
    .status = Symbol.new(operation.storage.status),
    .durability = operation.storage.synced ? <synced> : <unknown>,
    .diagnostic = operation.storage.message
  };
  if (operation.view.status != <ok>) return;
  if (operation.kind == <open>) operation.view.store = operation.opened_store;
  if (operation.kind == <list>) {
    for (size_t i = 0; i < operation.storage.count; i++)
      if (!_name((String)operation.storage.names[i])) {
        file_store_result_set(&operation.storage, "unavail", "The directory contains an unsupported filename.");
        operation.view.status = <unavail>;
        return;
      }
    operation.view.count = operation.storage.count;
  }
  if (!operation.version) return;
  operation.version.token = operation.storage.token;
  operation.storage.token = NULL;
  operation.version.length = operation.kind == <read>
    ? operation.storage.length : operation.written_length;
  operation.view.version = operation.version;
  operation.view.length = operation.version.length;
  if (operation.kind == <read>) operation.view.bytes = operation.storage.bytes;
}

static void _reject(FileOp operation, String status, String diagnostic) {
  file_store_result_set(&operation.storage, status, diagnostic);
  _completed(operation);
}

static void _dispose(FileOp operation) {
  operation.opened_store.close();
  operation.version.close();
  file_store_result_close(&operation.storage);
  free(operation);
}

static void *_allocate(size_t size) {
  void *value = calloc(1, size);
  if (!value) raise %(alloc-fail (operation "FileStore.allocate"));
  return value;
}

static char *_own(const char *text) {
  char *copy = strdup(text);
  if (!copy) raise %(alloc-fail (operation "FileStore.copy"));
  return copy;
}
