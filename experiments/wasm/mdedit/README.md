# Wave 20. Write Markdown offline

[Open MDEdit](https://flake.org/apps/mdedit-offline/) to try the compiled
editor. The 12 static files total 11,530,353 bytes before HTTP compression.
The phone runs the editor without a compiler or a local server.

The experiment uses [MDEdit v0.2.6](https://github.com/gwf/x2c-mdedit/tree/v0.2.6).
It has a separate address and separate storage names from the
[regular release](https://flake.org/apps/mdedit/). Both share the flake.org
origin. Use test notes and keep an exported copy of anything important.
There is no sync. Removing website data or losing browser storage can
remove the drafts and the offline app.

## Try it on an iPhone

1. Open [MDEdit](https://flake.org/apps/mdedit-offline/) in Safari.
   Use **Share** > **Add to Home Screen**. Turn on **Open as Web App**
   if shown. Tap **Add**. See [Apple's instructions](https://support.apple.com/guide/iphone/open-as-web-app-iphea86e5236/27/ios/27).
2. Open the new icon while online. Check that the page opens without
   Safari controls. Tap **Files** and wait for **Ready offline**. Use the
   installed app for the whole test. Safari can have separate data.
3. Tap **New note** and give it a fresh name. Tap the keyboard button.
   Type two lines, delete a character and rotate the phone. Check that
   the keyboard leaves the insertion point visible. Hide the keyboard.
   Try the Undo and Redo arrows, then **Edit** > **Select All** and
   **Edit** > **Copy**. Paste in a new note with the keyboard open.
4. Add a word and wait for **Draft saved**. Switch apps and return.
   Check the word. Quit MDEdit from the app switcher. Disable cellular
   data and Wi-Fi. Open the icon again and check the entire draft.
5. Change a word offline. Choose **Files** > **Save note**. Wait for
   **On device**, quit and reopen. Verify the change. Restore connectivity.
6. Choose **Files** > **Export Markdown**. Download the file or use
   **Share file** if available. Open the export on another device.
   Use **Import a copy** with a fresh name and edit it. Check that
   the original in Files stayed unchanged.

Record the phone model, iOS version and first failing step. Installation,
the software keyboard, touch selection, clipboard permissions, switching
apps, file picking and the share sheet still need a physical iPhone test.

## What changed

- [build.py](build.py) exports the pinned release and applies the
  [web-only changes](editor.patch) in a temporary directory. The editor
  uses the MDEdit release toolchain, including its existing FileStore
  patch. This wave changes no x2c compiler, runtime or x2cui sources.
- The release required Memory64 on a Mac where WKWebView lacked it.
  Emscripten's `MEMORY64=2` lowers the memory accesses. This build still
  requires JavaScript Promise Integration (JSPI) and WebGL 2.
  Emscripten 6.0.13 warns that this mode is deprecated.
- The [web interface](app.js) sends committed text, Return and Backspace
  into the editor input queue. It wakes the SDL event loop on input.
  The editor retains its own selection, Markdown model and undo history.
  The browser adjusts the canvas to the visible viewport.
- The app stores the last session ID locally. It keeps note names out of
  the URL. The existing session code normally schedules a checkpoint
  350 ms after an edit, with a two-second deadline during continuous
  typing. Wait for **Draft saved** before quitting. **Save manually**
  can indicate a storage problem or a document with too much text or
  undo history for automatic checkpoints. Save and export a copy.
- Import accepts UTF-8 text smaller than 16 MiB, subject to editor limits.
  An existing name prevents replacement. Export takes the current
  Markdown, including unsaved edits. **Save note** updates the local
  copy. It does not write back to the original file in Files.
- [package.mjs](package.mjs) reuses the [offline worker](../app/worker.js)
  and the release icon and notices. The worker checks each file digest.
  Updates wait for open windows to close. The worker caches app files
  separately from the note databases.

## Rebuild and check

Use a local x2c-mdedit checkout at v0.2.6 for the toolchain script.
The test used its existing SDK, Emscripten 6.0.13, Node 26 and Python 3
on macOS. To build a fresh SDK, set `MDEDIT` to that checkout's absolute
path and run these commands from the x2c root.

```sh
work=$(mktemp -d /tmp/mdedit-app.XXXXXXXX)
"$MDEDIT/tools/build-toolchain" "$work/sdk"
X2C_HOME="$work/sdk" python3 experiments/wasm/mdedit/build.py "$MDEDIT" "$work/app"
```

Serve the resulting directory over HTTPS or localhost. A first build can
download SDL2. Use a fresh Emscripten cache for distribution. A reused
SDL2 archive embedded the previous builder's home directory in the Wasm.
The published build used a fresh archive.

With the site dependencies and Playwright Chromium installed, run
the optional [browser test](../../../site/tests/mdedit-browser.mjs).

```sh
node site/tests/mdedit-browser.mjs https://flake.org/apps/mdedit-offline/
```

Chromium reported no installability errors. The test imports Markdown,
selects and copies text, pastes a replacement, undoes and redoes it,
and creates a second note. It uses a simulated clipboard. After a full
browser restart offline, the draft export matched the original export.
Explicit save, reload and rejection of invalid UTF-8 also passed.
In a separate check, editing a 132,660-byte note triggered **Save
manually**. The text after explicit save and reload matched the export.

All 12 files fetched from flake.org matched the tested package. A second
build passed the same browser check, but 44 of the 10,619,851 Wasm bytes
differed. The cause is unknown. The worker digest also changed. Keep the
tested worker and Wasm file together when distributing a build.

Mac WKWebView launched the public page. A separate local check used the
downloaded files with HTTP caching disabled. The check stopped the server
and reopened the app in the same WebKit session. Both the recovered draft
and the explicitly saved note exported the expected text.

A UTF-8 sample with headings, a list and bold text survived import and
export byte for byte. The native Mac editor rendered the exported file
as its offscreen sample using `--shot`. This checks Markdown exchange.
It does not exercise the Mac file picker or the iOS share sheet.
