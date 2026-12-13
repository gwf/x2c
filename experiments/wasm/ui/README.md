# Wave 7. Rebuild the x2cui counter with Wasm tools

The [counter](../../../packages/x2cui/examples/counter.x) ran in Chromium
after changing its heading to "Edited in Wasm". Clicking **Add one**
changed the count from zero to one. Both versions logged the same
Emscripten main loop timing error on startup.

Node hosted the [Wave 6](../browser/meta.md) Wasm translator, project
helper, Clang and LLD. Chromium ran the resulting program with the
original counter's JavaScript and a real WebGL canvas. The native tools
built the SDK and original counter once. The edit used only Wasm tools.

## Reproduce

Use the Wave 6 prerequisites and a fresh stage zero. Set `site` to the
absolute directory produced by the Wave 6 build with `--meta`. Run these
commands at the repository root. The observed tool versions were Node
26.12.1 and Emscripten 6.0.13. Use a browser with Memory64, JSPI and WebGL2.

```sh
out=$(mktemp -d /tmp/x2c-counter.XXXXXXXX)
make wasm-runtime
make -C packages/x2cui builds/web/counter.rsp
prefix=$(CC=emcc AR=emar python3 -B packages/tools/deps.py path packages/x2cui/dependency-wasm.json prefix)
lib=$(dirname "$(emcc -m64 --print-file-name=libc.a)")
(
  cd packages/x2cui
  tools/wasm-cc -O0 -g2 @builds/web/counter.rsp -o "$out/base.mjs" \
    -sALLOW_MEMORY_GROWTH=1 -sEXIT_RUNTIME=1 -sINITIAL_MEMORY=64MB \
    -sMAXIMUM_MEMORY=1GB -sSTACK_SIZE=8MB -sMODULARIZE=1 -sEXPORT_ES6=1 \
    -sENVIRONMENT=web -sJSPI -sASYNCIFY_IGNORE_INDIRECT=1 \
    -sMIN_WEBGL_VERSION=2 -sMAX_WEBGL_VERSION=2 -sGL_ENABLE_GET_PROC_ADDRESS=1
)
node experiments/wasm/ui/counter.mjs "$site" "$out" "$prefix" "$lib"
cp experiments/wasm/ui/index.html "$out/"
python3 -m http.server 0 --bind 127.0.0.1 --directory "$out"
```

Open `/?base` to see "A tiny counter". Open `/` for the edited program.
Click the button several times. The script also writes the changed x2c
source and its generated C to the temporary directory.

## Limits

- The translator sees a reduced interface. It omits the menu and view
  units and retains only the `App.open` macro from the exit unit. The SDK
  contains the full libraries. Set `FULL_UI=1` on the Node command to
  reproduce the failure with all sources. Clang rejected `TextField` and
  `Ui` in the project helper's `group-6.c`. Its included header defined
  `x2cui__TextField` and `x2cui__Ui`. Native stage zero translated the same
  edited source with all units. The C differed only in the numeric guard.
- The helper made 3,382 queries. The object measured 2,769 bytes and the
  linked program 2,243,821 bytes. The script compares names and kinds of
  all 400 imports and 29 exports against the unoptimized original. A
  different program can need additional JavaScript imports. Using the
  optimized wrapper left one unmatched import, `invoke_i`, in an earlier
  trial.
- The next useful test is to resolve the full package helper failure.
  Browser-side compilation and general SDK packaging remain untested.
