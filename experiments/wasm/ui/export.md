# Wave 12. Export a standalone application

1. Build the [UI preview](README.md) and open `/try/?example=x2cui/counter`.
2. Edit the heading and press **Compile**. The program remains stopped.
3. Click **Export Application** below the output pane. Open `counter.html`
   in a compatible browser. Click **Add one**.

You can also export while the program runs. The editor keeps the bytes
from the last successful UI link alongside the compiled module. Editing
the source clears both. Export uses those bytes without running the
compiler or interrupting the app. The [exporter](export.mjs) loads the
display bindings and notices from the site and embeds them in the file.
The program opens offline with fresh state and a temporary filesystem.

The file includes the gzip-compressed Wasm program, Emscripten's JavaScript,
the [same display code](display.mjs) as the editor, and notices for the
runtime, UI libraries, fonts and tools. It contains no compiler or editor.
Use trusted programs. The default file requires Memory64, JSPI, WebGL 2,
gzip decompression and Uint8Array base64 decoding.

[Wave 14](apple/README.md) updates the Memory64 bindings for Safari 27.3
and adds an Xcode project for either format. Rebuild the UI package and
export again to get the updated bindings. The measurements below describe
the earlier files.

## Wave 13. Run on WebKit without Memory64

For an exported file from this checkout, run the optional conversion at
the repository root with the same toolchain used to package the editor.
Choose a new output path.

```sh
node experiments/wasm/ui/package.mjs --lower counter.html counter-webkit.html
```

The [packager](package.mjs) extracts the already linked program. Binaryen
changes the memory and table indexes to 32 bits. The program retains its
64-bit C data layout. The UI build caps memory at 1 GiB. This experiment
does not establish equivalence for arbitrary address calculations.

The packager regenerates the JavaScript bindings with Emscripten's
`-sMEMORY64=2`. Converting only the Wasm produced a visible counter but
failed on input. The original host passed a BigInt to the converted
table's `get` method. The converted host uses numbers for both table
indexes and memory growth. The file still requires JSPI and WebGL 2.
Emscripten 6.0.13 warns that this
[compatibility mode is deprecated](https://github.com/emscripten-core/emscripten/issues/27952).
The browser export continues to use Memory64.

## Checks on December 13, 2026

| Application | Browser export, bytes | Converted HTML, bytes |
| --- | ---: | ---: |
| Counter | 1,498,266 | 1,440,047 |
| Orders | 1,511,758 | 1,452,787 |
| Mail | 1,519,834 | 1,459,751 |
| To Do | 1,523,354 | 1,462,135 |

- I downloaded all four after **Compile**. Each embedded program matched
  its [Wave 11](../wave11.md) SHA-256. Chromium opened the files offline
  without HTTP requests. The [browser test](../../../site/tests/try-browser.mjs)
  also exports a running counter. The first click in the file printed 7.
  The next click in the original tab printed 14.
- Chromium with a 390 by 844 touch viewport opened both sets of files.
  A simulated tap on the edited counter printed 7 in each version.
- An offscreen macOS 27.2.1 WKWebView rejected the original counter with
  `Memory64 is not enabled`. The four converted apps initialized canvases.
  I loaded the edited file with `loadFileURL:allowingReadAccessToURL:`
  and sent synthetic mouse events to the canvas. Two fresh runs printed
  7 and 14. I used the normal WebKit scheduler for these runs.

These checks did not include an iPhone, iPad, iOS simulator, device
memory measurements or background and foreground transitions.
