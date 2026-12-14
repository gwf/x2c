# Wave 21. Ship a Home Screen app

Build the application on a development machine. Run one command to turn
its public files into an installable directory for a static HTTPS host.

```sh
node experiments/wasm/app/package.mjs public release
```

The [packager](package.mjs) uses Node 26 with no npm dependencies. It
does not compile source code or run the application. The phone receives
the app and its assets. The developer can use x2cui, ordinary HTML and
JavaScript, or any other runtime that already works in the browser.

## Prepare the public directory

1. Put only the files you intend to distribute in `public/`. Include
   licenses and all resources needed offline. Nested directories work.
   The command includes every regular file outside dotfiles and hidden
   directories. It rejects symbolic links. Reserve `worker.js` for the
   generated service worker.
2. Put `<!-- home-screen -->` once in the head of the UTF-8 `index.html`
   in place of existing manifest and icon links. This line expands into
   the links and an inline module that registers the worker. Allow that
   module in the host's script policy. Optionally place
   `<output id="offline">Preparing offline access...</output>` in the
   body for installation and update messages.
3. Provide `app.webmanifest` with a name and local icons. The first PNG
   supplies the Apple touch icon. See the [example](pace/app.webmanifest).
   The existing [x2c application packager](../../../tools/app-package/README.md)
   already generates a manifest and icon from the declared artwork.
   Use the public assets after release exclusions and notice collection.
4. Use paths relative to the app directory. Use ordinary file names
   without URL delimiters, percent escapes, backslashes or outer spaces.
   The packager sets standalone display, start URL and scope. It removes
   an explicit manifest ID so the resolved directory URL identifies the app.
5. Run the command with a new destination directory. Upload the contents
   unchanged under a dedicated HTTPS path. Serve Wasm as `application/wasm`
   and JavaScript as JavaScript. For individual uploads, publish
   `worker.js` last. Keep the URL stable when updating the app.

## Install on iPhone

Open the app's directory URL, including its trailing slash, in Safari.
Use **Share** > **Add to Home Screen**. Enable **Open as Web App** and
tap **Add**. See [Apple's instructions](https://support.apple.com/guide/iphone/open-as-web-app-iphea86e5236/27/ios/27).

Open the new icon online. Wait for **Ready offline** in that window.
Quit it from the app switcher, disable cellular data and Wi-Fi, then
open the icon again. Try an action that uses a packaged resource.
Restore connectivity. Test saved data from the installed window because
the Safari tab can have separate storage.

## Try a small x2c app

[Pace Card](pace/index.html) uses ordinary HTML controls and one
[x2c function](pace/pace.x). Its [build script](pace/build.sh) translates
the function, compiles with the usual 64-bit x2c header layout, and
links just the calculation. Binaryen lowers the memory index to 32 bits.
This works for this import-free calculation. The example exercises no
pointers, allocation or x2c runtime calls.

With a built stage zero and Emscripten on PATH, run from the x2c root.

```sh
work=$(mktemp -d /tmp/pace-card.XXXXXXXX)
experiments/wasm/app/pace/build.sh "$work/public"
node experiments/wasm/app/package.mjs "$work/public" "$work/pace-card"
python3 -m http.server 8000 --bind 127.0.0.1 --directory "$work"
```

Open [the local app](http://127.0.0.1:8000/pace-card/) on the same Mac.
Tap **+** once. The pace changes from 5:30 to 5:35 per kilometer and
the 5 km time changes from 27:30 to 27:55. For a phone, host only the
contents of `pace-card/` over HTTPS.

## What the packager owns

[bundle.mjs](bundle.mjs) takes public bytes and the standard manifest.
It adds the [installation code](install.js), hashes each file in path
order and includes the [worker code](worker.js) in the revision. The
worker caches only those assets. It ignores query strings when matching
packaged files. Do not use a packaged path for a dynamic endpoint.

An incomplete upload fails the integrity check. The installed version
stays available. A complete update waits for open windows to close so
a running app can still request files from its own version. Only the
self-contained x2cui export opts into immediate activation. Each app
cleans up its own caches. Apps under one origin still share browser
storage access. Keep data names separate and export important data
before clearing website storage.

The application owns the following behavior.

- [Pocket Counter](../ui/web-app.md) uses IDBFS for its working files.
  The browser ZIP exporter and the local WebKit conversion use the same
  packaging code.
- [MSet](../mset/README.md) bundles its dedicated renderer workers and
  saves the view. Each worker still needs a self-contained script on
  the tested WebKit version.
- [MDEdit](../mdedit/README.md) handles text input, draft checkpoints,
  local storage names and file exchange.
- Pace Card needs no JSPI, WebGL, Memory64 or Emscripten JavaScript host.
  Packaging does not remove those requirements from other apps.

## Verification on December 14, 2026

| Package | Files | Bytes before HTTP compression |
| --- | ---: | ---: |
| Pace Card | 5 | 9,781 |
| Pocket Counter, WebKit conversion | 5 | 1,488,858 |
| MSet | 17 | 2,018,221 |
| MDEdit | 12 | 11,530,872 |

The 74-byte Pace Card module had no imports. Native and Wasm builds
agreed on all 340 combinations of four distances and 85 slider positions.
In macOS WKWebView, each app reopened and performed an action after its
loopback server stopped. These checks used the same WebKit session.

In a fresh Chromium profile, local copies of the three previous releases
saved a count, a palette change and an unsaved draft. After updating the
same URLs and taking the browser offline, all three new pages opened
with the expected data. The published sites did not change. Installation
and offline restart on a physical iPhone remain unverified.

With site dependencies and Playwright Chromium installed, run the optional
[CLI check](../../../site/tests/home-screen-browser.mjs) from the x2c root.

```sh
node site/tests/home-screen-browser.mjs
```

The check uses plain HTML without Wasm. It verifies a nested asset,
directory scope, the Apple icon link, a waiting update and offline startup.
The existing [browser export](../../../site/tests/web-app-browser.mjs),
[MSet](../../../site/tests/mset-browser.mjs) and
[MDEdit](../../../site/tests/mdedit-browser.mjs) checks exercise the
application-specific behavior.
