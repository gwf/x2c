# Export a Home Screen web app

A user opens one HTTPS address to get the compiled x2cui application.
The browser can start the app offline after the first installation.
The app uses ordinary files to save data on the device. Opening it does
not download the editor, x2c, Clang or LLD.

## Try Pocket Counter on iPhone

1. Open the HTTPS address of your [Pocket Counter export](#create-your-own) in Safari.
2. Tap **Share**, then **Add to Home Screen**. Enable **Open as Web App**
   and tap **Add**. See [Apple's instructions](https://support.apple.com/guide/iphone/open-as-web-app-iphea86e5236/27/ios/27).
3. Open the new icon while online. Check for a separate window without
   Safari controls. Wait for **Ready offline** in that window.
4. Tap **Reset**, then **Add one** twice. Check for 2. Wait until
   **Saving files...** clears before closing the app in the App Switcher.
5. Turn on Airplane Mode and make sure Wi-Fi is off. Reopen from the icon.
   Check for 2, then tap **Add one** and check for 3. Restore connectivity.

Use the installed window for all three taps. A Safari tab and a Home
Screen app can have separate storage. A reload in the editor starts fresh.

## Create your own

1. Build the [local UI editor](README.md#build-the-ui-editor).
   Use localhost or HTTPS so the editor can compute file digests.
2. Open `/try/?example=x2cui/pocket-counter`. Edit the program, press
   **Compile**, then **Export Web App**. Choose the Home Screen name and
   click **Download ZIP**. The name also supplies initials for the icons.
   The program chooses its window title with `App.open`.
3. Unzip the five files together in a dedicated directory on an HTTPS site.
   Open the directory URL with its trailing slash. Serve the files
   unchanged, with JavaScript enabled for `worker.js`. For a local test
   on the same computer, run `python3 -m http.server 8000 --bind 127.0.0.1`
   in the parent directory and visit the app folder on that port.
4. To update, replace the files at the same URL. Publish `worker.js`
   last. Open while online and reopen after the update message.
   Keep the URL stable to retain access to saved files.

**Export Application** still creates a [single HTML file](export.md)
with a temporary filesystem. Both exports reuse the linked program.
Neither copies the editor session or its files into the download.
The optional SDK build installs fflate 0.8.2 in a temporary directory.
Only the web export action loads the ZIP writer.

## Program and data

The [exporter](web-app.mjs) includes the compiled program, display code
and notices in `index.html`. The web manifest requests standalone display
and uses the app directory as its start URL and scope. Icons are 192 and
512 pixels square. The [service worker](../../tools/app-package/home-screen/worker.js) caches the HTML,
manifest and icons. It serves only those resources and the directory
entry. The browser manages the worker script itself.

The worker revision covers the four file digests and the worker logic.
Installation requests the exact files with integrity checks. A failed
download leaves the old version active. A successful update can take
effect on the next navigation because the running document already has
its whole program. Cleanup applies only to caches for this scope.

The [web runtime](web-runtime.mjs) mounts Emscripten IDBFS in a working
directory named from the app URL. It reads IndexedDB before calling
`main`. A failed restore stops startup. IDBFS queues changes for
asynchronous storage when files close. Each folder has a separate
database on the origin. The folders share the same web origin, so use
trusted code. Use one open copy per app. Writes from concurrent windows
can conflict. A forced quit can interrupt a write. Clearing website data
or browser eviction can remove files and the offline copy.

[Pocket Counter](../examples/pocket-counter.x) writes `count.txt` after a change.
The original counter holds its count in a local variable and still
starts at zero. [To Do](../../packages/x2cui/examples/todo.x) already
writes a relative file. The exporter does not snapshot Wasm memory.

## Apple compatibility

The editor exports Memory64. For WebKit without Memory64, use the
[conversion](export.md#run-on-webkit-without-memory64)
on the extracted directory with the same SDK toolchain. Choose a new
output directory. The conversion rebuilds the display bindings and
recomputes the worker digests. Both versions require JSPI and WebGL 2.

```sh
node wasm/ui/package.mjs --lower pocket-counter pocket-counter-webkit
```

## Check the export

The [optional test](../../site/tests/web-app-browser.mjs) uses Chromium
and the system unzip command. Run it against the local editor.

```sh
node site/tests/web-app-browser.mjs http://127.0.0.1:PORT/
```
