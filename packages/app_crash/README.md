# Local crash reports

A native app can offer an OS crash report on its next launch. The banner
shows the crash date and the reported version when available, even after
an update. For example, “MDEdit 0.2.0 crashed on 2026-12-10.” The optional
x2cui notice leaves the workspace usable until the user chooses **View
Report**. The preview, **Copy Report**, and **Open Support Page** are separate
actions. Opening the support page sends only the configured URL to the host
browser. The user decides whether to paste and submit anything.

Build and install the native bundles from the same checkout with the same
compiler. Install file_store first because app_crash uses its native
per-user preferences store.

```sh
for package in file_store app_crash; do
  make -C "packages/$package" X2C="$X2C_HOME/bin/x2c" bundle
  "$X2C_HOME/bin/x2c" install "packages/$package/builds/bundle/$package-native.tar.gz"
done
```

For x2cui, generate identity from the app manifest with an HTTPS `support`
page. Compile the installed `include/app-crash-notice.x` as a source unit
and put its directory on the x2c include path. Keep the notice for the
lifetime of the window.

```c
#include "app-identity.h"
#include "app-crash-notice.x"

auto AppCrashNotice notice = AppCrashNotice.new(String.new(APP_ID), String.new(APP_SLUG),
    String.new(APP_NAME), String.new(APP_SUPPORT));
while (app.frame()) {
  notice.draw(ui);
  draw_document(ui);
}
```

A custom input hook yields events for which `notice.owns_input(ui, event)`
returns true. To build another front end, import `app_crash` with `AppCrash`.
Create `auto AppCrash report = AppCrash.new(id, executable)` once on startup.
`phase()` returns `<checking>`, `<available>` or `<none>`. Present
`message(name)` in the banner and `text()` verbatim in the preview when available. Call `dismiss()` to record the incident
key. The package stores only that key. The OS owns the original crash file.

## Available evidence

- **macOS.** The reader matches the bundle ID and executable in the user's
  DiagnosticReports IPS files. It skips reports whose executable path is in
  `/tmp`, `/var/tmp`, or the per-user temporary directory under `/var/folders`,
  including their `/private` equivalents. Other installations and earlier
  versions remain eligible. The preview identifies the crashed version,
  build, executable UUID, exception, and available faulting-thread image UUIDs
  and offsets. Match UUIDs against the release dSYM using `dwarfdump --uuid`.
- **Ubuntu.** The reader checks the current user's Apport report for the
  installed executable. The report identifies the crashed Debian package
  version and signal. Available stack symbols come from Apport. Build or
  revision details absent from the record are marked unavailable.
- **Browser.** Import `showAppFailure` and `watchWasmFailures` from the SDK's
  `etc/app-support.js`. Pass the generated web identity. The page can show
  module failures and observable Wasm traps, with available Wasm function
  indexes and offsets. Keep the matching module and Emscripten symbol map.

The native scan reads completed, accessible OS records in the background.
A later launch can pick up a report the OS was still writing. An ordinary
quit, a missing report, or a disabled collector produces no notice. The
browser needs a live page to display a failure. Documents, command lines,
environment variables, and raw crash dumps stay out of the copyable report.

Use [x2c-app-package symbols](../../tools/app-package/README.md#keep-private-debugging-symbols)
to keep release binaries and symbols together. The macOS reader fixture is
`python3 tests/test_report_macos.py`. With Playwright available, run
`node tests/browser.cjs` for the Chrome trap, clipboard and support-link checks.

## Automated runs

Call `AppCrash.mark_test(fixture)` on the main thread before test setup or
window creation. Pass true for a dedicated test mode. The method also
recognizes CUI_SCREENSHOT and X2C_APP_TEST=1. Set the latter only on a test
process when automating an ordinary launch.

The OS still records failures. The reader skips reports containing the
reserved main thread name `x2c-test-run` (macOS thread names or Apport
ProcStatus). This works even when another thread faults. Skipping a report
does not acknowledge any incident. Reports without a marker stay eligible
under the usual identity checks. On macOS the reader also recognizes the
older MDEdit window check by its executable's md_native_check frame.
