# Wave 19. Install MSet from the web

[Open MSet](https://flake.org/apps/mset-offline/) to explore the Mandelbrot
set. The app runs the compiled renderer and controls on the device.
The 17 files total 2,017,799 bytes before HTTP compression. They include
the icon and licenses. The browser needs no compiler or local server.

This experiment packages the viewer from
[MSet v0.2.11](https://github.com/gwf/x2c-mset/tree/v0.2.11).
The [release page](https://flake.org/apps/mset/), existing links and native
downloads stay separate. The viewer uses its own browser interface.
The [Wave 18 editor](../ui/web-app.md) still exports x2cui programs.

## Test the Home Screen app

1. Open [MSet](https://flake.org/apps/mset-offline/) in iPhone Safari.
   Use **Share** and select **Add to Home Screen**. Enable
   **Open as Web App** and tap **Add**. See [Apple's instructions](https://support.apple.com/guide/iphone/open-as-web-app-iphea86e5236/27/ios/27).
2. Open the new icon while online. Check that MSet opens without Safari
   controls. Tap **MSet** at the upper left and wait for **Ready offline**.
3. Close the menu. Drag to pan and pinch to zoom. Tap the thin strip
   at the bottom, then the right arrow to change the palette.
   Wait a moment, then quit the app from the App Switcher.
4. Enable Airplane Mode and turn Wi-Fi off. Reopen the icon. Check the
   view and colors. Zoom again to check that new detail appears.
   Try **MSet** > **Download snapshot** and **Reset view and palette**.
5. Restore connectivity. Record the iPhone model, iOS version and any
   failed step. A physical iPhone run of this package is still pending.

Use the installed window for these steps. A Safari tab can have separate
storage. The app saves MSet's view fragment locally after a 200 ms pause
or when the page becomes hidden. A link with an explicit view takes
precedence and becomes the last view. Reset restores the original view
and colors. Storage eviction or clearing website data can remove the
offline copy and the last view.

## Build a separate copy

Use a fresh export of the release so that Git expands the commit in
`app-release.json`. Start in this x2c checkout with the site dependencies
installed (`npm ci --prefix site`), Node 26, Emscripten 6.0.13 and the
MSet build prerequisites. Set `MSET` to a local x2c-mset checkout and
`NOTICES` to the matching release's `apps/mset/notices.txt`.

```sh
work=$(mktemp -d /tmp/mset-app.XXXXXXXX)
mkdir "$work/src"
git -C "$MSET" archive v0.2.11 | tar -xf - -C "$work/src"
(
  cd "$work/src" || exit 1
  GPU=1 tools/build-toolchain "$work/sdk" &&
  X2C_HOME="$work/sdk" \
    EMCC_CFLAGS="-sMEMORY64=2 -sSINGLE_FILE=1 -sSINGLE_FILE_BINARY_ENCODE=0" \
    make GPU=1 STILL_OUTPUT=builds/offline web-build
)
node experiments/wasm/mset/package.mjs "$work/src/builds/offline" "$NOTICES" "$work/mset"
```

An existing GPU SDK from the same toolchain pin can replace the SDK
build. The test used that option. Serve the output directory unchanged
at its own HTTPS path, or use localhost for a local test. Publish
`worker.js` last when replacing files individually.

## What the package changes

- The original release modules failed to load in macOS WKWebView with
  Memory64 disabled. Emscripten's `MEMORY64=2` lowers the memory accesses
  for that browser. Emscripten 6.0.13 marks the option deprecated.
  This is a compatibility experiment. The build uses the original x2c
  compiler, runtime, MSet sources and public interfaces.
- In the first offline build, WebKit loaded the page and reported a
  successful installation. Its dedicated rendering workers still
  requested imported scripts and Wasm from the server. With the server
  stopped, the renderer failed. The build now embeds Wasm in each
  binding. [Rolldown](package.mjs) bundles the renderer and its worker
  imports into one module. The page reuses the same module. Only a
  [worker](renderer.mjs) starts the job loop.
- The [app](app.js) uses the viewer's existing messages, URL format
  and PNG export. The [service worker](../app/worker.js) verifies each
  resource against its digest. It ignores the query and view fragment
  for cache lookup. An update waits for open MSet windows to close so
  new rendering workers use the same version as the page. Each app
  manages its own cache under its own directory.

## Repeat the desktop checks

With the site dependencies and Playwright Chromium installed, run
the [browser check](../../../site/tests/mset-browser.mjs) against a
directory URL ending in a slash.

```sh
node site/tests/mset-browser.mjs https://flake.org/apps/mset-offline/
```

Chromium reported no installability errors. The test pans and zooms
with two touch points, changes the palette, saves a PNG, closes the
browser and reopens the same profile offline. The restored 780 by 1688
PNG matched byte for byte. An explicit shared link and reset both
worked offline. In a separate comparison the opening canvas matched
the release viewer at the same resolution.

On a Mac with Xcode and Python 3, run the [WebKit check](offline.swift)
on a local package. It starts its own loopback server, changes the
palette, stops the server and opens the app again in the same WebKit
session. It waits for a completed render and another palette change.
The earlier package with separate worker imports failed this check.
The published package passed.

```sh
swiftc -parse-as-library experiments/wasm/mset/offline.swift -o "$work/check"
"$work/check" "$work/mset"
```
