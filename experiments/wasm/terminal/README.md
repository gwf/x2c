# Run a text program in a web terminal

Build on the development machine. Serve the resulting directory as static
files, or feed it to the existing Home Screen commands. Both use the same
program, terminal and worker. No compiler or remote shell runs on the site.

## Build a program

For an installed compiler, run `x2c web build program.x public`.
See [the command reference](../../../docs/src/reference/cli.md#x2c-web).
The commands below use the checkout compiler from the x2c root.
Use a prepared stage zero (see the repository
[quick start](../../../agents/quick-start.md)), Python 3, npm and Emscripten
with emcc and emar on PATH. The proof of concept used Emscripten 6.0.13.
Use a fresh public directory for each app. Keep private files outside it.

```sh
t=experiments/wasm/terminal
d=$(mktemp -d /tmp/x2c-terminal.XXXXXXXX)
builds/0/x2c web build "$t/raw.x" "$d/public"
python3 -m http.server 8000 --bind 127.0.0.1 --directory "$d/public"
```

Open [the terminal](http://127.0.0.1:8000/). Move the character with
w, a, s and d. Resize the window and press q. [raw.x](raw.x) uses
tcgetattr, cfmakeraw, tcsetattr, poll, read, TIOCGWINSZ and ANSI sequences.
[hello.x](hello.x) uses ordinary line input. Flush prompts before reading.

Replace the source with your own program. Pass additional x2c translation
units after the first, each with a distinct basename. The build links the
x2c runtime. For termbox2, prepare its pinned header.
The native builder identifies the package from the translation dependencies.
For example, build the existing incident filter with its default input file.

```sh
make -C packages/termbox2 prepare
examples=packages/termbox2/examples
builds/0/x2c web build \
  --embed-file "$examples/incidents.log@/examples/incidents.log" \
  "$examples/incident-filter.x" "$d/filter"
```

Repeat --embed-file for additional public files. The checkout helper
`build.py` also builds the component and the demo. Its --stage selects another
prepared x2c checkout. --headers selects the directory containing the pinned
termbox2.h. Build the four examples together with the following command.

```sh
npm ci --ignore-scripts --prefix "$t"
python3 -B "$t/build.py" "$d/demo" --demo
```

## Choose a host

- **Ordinary website.** Serve the directory unchanged, including its notices.
  Use JavaScript MIME types for .mjs and application/wasm for .wasm.
  A subdirectory works. Opening index.html as a local file does not.
- **Home Screen.** Set the name and icon in the public directory before
  packaging. The default is the x2c terminal. Use the existing
  [web commands](../../../docs/src/reference/cli.md#x2c-web) with Node 26.
  Preview and host require the existing trusted mkcert setup.

```sh
x2c web preview "$d/public" 127.0.0.1 8444
# Or save an installable package and serve that package.
x2c web pack "$d/public" "$d/release"
x2c web host "$d/release" 127.0.0.1 8444
```

The Home Screen service worker caches the files for offline use.
Packaging does not change browser requirements. Tested in Chromium 159
on macOS. iOS, Safari and software keyboards remain unverified.

## Embed in another page

Keep the built files together. Reference the loader relative to the page.
Give the element a height. It measures the available grid and sends resize
events to the program.

```html
<script type="module" src="./public/terminal.mjs"></script>
<x2c-terminal src="./public/program.mjs" autoplay style="height:70dvh"></x2c-terminal>
```

Without autoplay, click Run or call the element's `run(url, args)` method.
For example, the [demo](index.html) calls
`terminal.run('./incident-filter.mjs', ['/incidents.log'])`.
Run replaces the current session. Restart repeats its arguments. Use
`focus()` for keyboard input and `stop()` to terminate the worker.
Removing the element also stops it. Listen for `terminal-state` on the
element. The event's `detail.state` is loading, running, exited, stopped
or error. Exits include `detail.code` and failures include `detail.error`.

For a component-only directory use `python3 -B "$t/build.py" "$d/component"` after npm ci. The worker
imports a trusted Emscripten ES module with its matching Wasm binary.
Use the link settings in [build.py](build.py), including the xterm-pty
JS library, JSPI, filesystem, EXIT_RUNTIME and exported ENV. A bare Wasm
binary lacks that adapter. The worker owns the PTY and runs the program.
The page forwards input and acknowledges output after xterm.js parses it.
Stop terminates even a busy loop and skips program cleanup. Each run gets
a fresh in-memory filesystem.

This experiment targets Memory64, Wasm exceptions, JSPI and module workers.
The virtual terminal supports a subset of Unix device operations. Programs
using other native libraries, host files, subprocesses or unsupported
system calls need separate porting work. Only load trusted programs.

## Optional browser check

With a local Chromium executable and the demo served at the specified URL,
run from this directory after installing the component dependencies.

```sh
npm install --no-save --ignore-scripts playwright-core@1.58.2
CHROMIUM=/path/to/chromium node check.mjs http://127.0.0.1:8000/
```

For a packed demo on localhost or HTTPS, append --offline. The check waits
for service worker control, disables the network, reloads and exercises
the programs, mouse selection, resize, restart and cancellation.
