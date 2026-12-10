# file_store

An optional x2c package for named byte files, with conditional saves on disk
and in browser IndexedDB. It has no CUI dependency. Applications use the same
operations on both backends and own their document dialogs and save policy.

This package is built from a checkout. No release bundle is published yet.

## Build and use

```sh
make -C packages/file_store check
make -C packages/file_store bundle
x2c install ./packages/file_store/builds/bundle/file_store
x2c build --output note packages/file_store/examples/note.x
./note
```

Without installation, add `--package-dir packages` to the build command.
The [note example](examples/note.x) creates, reads, replaces, and detects a
stale save. It uses a temporary directory and removes its files on exit.

The public `libfile_store.a` contains the x2c surface. Its C backend is a
separate `libfile_store_support.a` native dependency. The native response file
supplies that dependency to application links and compile-time helpers.
Bundles place it under `native/lib` and use a relocatable `{package}` path.

```c
import "file_store" with FileStore, FileStoreOptions, FileOp, FileResult, FileVersion;
```

Open with `FileStore.open((FileStoreOptions){backend, location})`.
`<directory>` requires an existing absolute native directory. `<browser>`
uses a database namespace within the current origin. Opening a namespace
initializes its IndexedDB schema. The native backend supports POSIX macOS
and Linux; the browser backend requires IndexedDB, Memory64, and secure
randomness for writes. Other targets return `<unavail>`.

For application settings, call `FileStore.preferences("org.example.myapp")`.
Use one stable app ID that is valid as a single filename. The returned open
operation has the same polling, status, and ownership contract as
`FileStore.open`. The store opens in these locations:

| Target | Location |
| --- | --- |
| macOS | `$HOME/Library/Application Support/<app-id>/` |
| Linux | `$XDG_CONFIG_HOME/<app-id>/`, or `$HOME/.config/<app-id>/` when the override is empty or relative |
| Browser | IndexedDB database named by the app ID within the current origin |

Missing native directories are created with mode 0700 subject to umask.
The application chooses its filenames, record format, defaults and migrations.

## Operations and ownership

- `store.list()` returns supported regular filenames. `operation.names()`
  copies a successful listing to an Array of caller-Scope Strings.
- `store.read(name, limit)` returns bytes and their version from one snapshot.
  Contents can be binary or empty. The limit bounds content allocation.
- `store.create(name, bytes, length)` commits only if the name is absent.
- `store.replace(name, version, bytes, length)` commits only if the current
  version matches. There is no unconditional overwrite operation.
- `operation.poll()` returns `<pending>` or `<done>` without allocating.
  `operation.result()` borrows the completed `FileResult` until close.
- `operation.take_store()` transfers an opened store exactly once.
  `version.copy()` owns a version independently of its source operation.
- Each class implements Cleanup. `close()` accepts NULL and returns NULL.
  A closed non-NULL handle must not be reused or closed again. For handles
  cleared explicitly, use `auto FileOp op = ...; op = op.close();`.

`FileResult` contains `kind`, `status`, `durability`, `diagnostic`, `store`,
`version`, `bytes`, `length`, and `count`. The diagnostic is a borrowed
NUL-terminated `const char *`; use `String.new(result.diagnostic)` to retain
it in a Scope. Bytes, versions, and diagnostics belong to the operation.
Only successful results expose content or version data. Class fields are
implementation details; callers use the methods above.

FileStore, FileVersion, and FileOp handles belong to the application thread.
Native calls complete synchronously, including lock waits. Browser calls
copy input names, expected versions, and content before returning; IndexedDB
completion runs on the browser application thread. The store and expected
version may close after submission. Closing a pending operation releases
caller interest; it does not cancel the transaction. Its completion releases
the remaining resources. Retain a pending save until its result is known.

Browser applications must yield to the event loop. With x2cui, request
`Ui.request_wakeup(seconds)` while operations remain pending and poll on the
next frame. file_store creates no UI wake timer or worker thread.

Names are single nonempty UTF-8 filename components, excluding `.` and `..`,
NUL, slash, and backslash. Browser names are case-sensitive. Native name
comparison follows the filesystem, but versions bind to the exact submitted
name. Open another store for a different directory. Unsupported filenames
among supported regular files make a native listing unsupported rather than
silently hiding those files.

## Commit guarantees

Native operations use a directory `flock`, held through comparison and
replacement. All cooperating saves in that directory serialize, including
saves to different names. There are no persistent lock files or sidecars.
Directory aliases use the same underlying lock. A native version contains
a content digest and length: changing and restoring identical bytes is
accepted. Browser versions use fresh random 128-bit tokens and compare
within one IndexedDB read/write transaction. Recreating a database does not
restart a revision counter.

Create cannot overwrite an existing name. Replacement publishes a complete
snapshot. Conflict and failures before commit preserve the destination.
External editors and raw filesystem writes can bypass native locks; this
package cannot prevent races with those writers. Store handles retain an
opened directory identity, rather than following later path replacements.

Native replacement rejects final-component symlinks and files with multiple
hard links. macOS copies existing metadata with `fcopyfile(COPYFILE_METADATA)`
before writing content and preserves mode, ownership, ACLs, and extended
attributes. Immutable or append-only files are rejected. Linux preserves
mode and ownership and rejects replacement when extended attributes exist;
Linux runtime behavior has not yet been validated. New files use mode 0666
subject to umask. Metadata failures before commit preserve the destination.

Native commits sync staged contents before publishing, then sync the parent
directory. `<ok>` with `<synced>` means both syncs succeeded. A directory sync
failure after publishing remains `<ok>` with `<unknown>` durability and a
diagnostic, because the save has already committed. An indeterminate publish
failure reports `<uncertain>`; reread before retrying.

IndexedDB success is reported only after transaction completion. Browser
durability is `<unknown>`: successful saving does not protect against storage
eviction, user clearing, or device failure. Ordinary Emscripten files remain
MEMFS; this package does not mount IDBFS or change Path/File behavior.

Statuses are Symbols: `<ok>`, `<not-found>`, `<conflict>`, `<invalid>`,
`<denied>`, `<quota>`, `<io-fail>`, `<unavail>`, `<uncertain>`, `<large>`,
`<alloc-fail>`, and `<busy>`. `<large>` reports the read limit; `<busy>` reports
a blocked database upgrade. Object allocation can raise `<alloc-fail>`.
Misuse of handles raises `<bad-arg>` or `<bad-state>`.

## Browser validation

Build x2c's browser runtime first, then the package and public API fixture:

```sh
make wasm-runtime
make -C packages/file_store web-test
python3 -m http.server 4418 --bind 127.0.0.1 --directory packages/file_store/builds/web
```

Open `http://127.0.0.1:4418/test-file-store.html` in a Memory64/JSPI browser.
The fixture uses temporary namespaces and removes them after testing.
`make -C packages/file_store web` builds both browser archives. At final
browser link time, use `builds/web/libfile_store.a` followed by
`builds/web/libfile_store_support.a`, the browser runtime, and the link recipe
in the Makefile. Keep the native response file and its host support archive
for compile-time helpers, including during WebAssembly translation. Do not
replace that response file with WebAssembly paths. When staging an installed
browser build, copy both browser archives into `wasm/lib` alongside the
installed native package.

The optional `tests/helper-link.x` fixture imports both `file_store` and
`x2cui`. Build it against an installed package set to check native helper
dependencies; compile it with the browser toolchain and link both browser
archives to check the target split. It opens no window or files.

Native checks cover binary and empty contents, limits, conflicts, input
snapshots, Scope lifetimes, cleanup, symlinks, hard links, and permissions.
The shared browser suite covers the same portable API and asynchronous
lifetimes. Backend probes additionally cover two-tab conflicts, reload,
blocked upgrades, malformed records, denial, and injected abort/quota errors.
Actual quota exhaustion, browser restart, Linux runtime, and device-failure
behavior remain untested.

The package uses no third-party library. Its sources use the repository's
license. No Lisp installer is supplied: pending operations and borrowed
native buffers remain on the x2c interface.
