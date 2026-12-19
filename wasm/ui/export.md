# Export a standalone application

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

## Run on WebKit without Memory64

For an exported file from this checkout, run the optional conversion at
the repository root with the same toolchain used to package the editor.
Choose a new output path.

```sh
node wasm/ui/package.mjs --lower counter.html counter-webkit.html
```

The [packager](package.mjs) extracts the already linked program. Binaryen
changes the memory and table indexes to 32 bits. The program retains its
64-bit C data layout. The UI build caps memory at 1 GiB.
Check any address calculations that could exceed the 32-bit range.

The packager regenerates the JavaScript bindings with Emscripten's
`-sMEMORY64=2`. Use the matching bindings for the converted
program. The converted host uses numbers for both table
indexes and memory growth. The file still requires JSPI and WebGL 2.
Emscripten 6.0.13 warns that this
[compatibility mode is deprecated](https://github.com/emscripten-core/emscripten/issues/27952).
The browser export continues to use Memory64.
