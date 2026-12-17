# Package Pace Card

Use the [shared Home Screen packager](../../../tools/app-package/README.md)
with Node 26 and a built or installed x2c web command. The
[browser exporter](../ui/web-app.md) uses the same installer and worker.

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
x2c web pack "$work/public" "$work/pace-card"
python3 -m http.server 8000 --bind 127.0.0.1 --directory "$work"
```

Open [the local app](http://127.0.0.1:8000/pace-card/) on the same Mac.
Tap **+** once. The pace changes from 5:30 to 5:35 per kilometer and
the 5 km time changes from 27:30 to 27:55. For a phone, host only the
contents of `pace-card/` over HTTPS.
