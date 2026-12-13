# Build a counter on an iPhone

This experiment runs the x2c translator, project helper, Clang, LLD and
the resulting app in the browser. The Mac serves the files and records
the results. Leave Developer Mode off. No app installation or signing is
required. The generated UI host targets Safari 27.3 or newer.

## Run the prepared kit

1. Put the Mac and iPhone on the same trusted Wi-Fi. Keep the Mac awake.
2. On the Mac, double-click **Start iPhone Test.command** in the extracted
   kit. Leave Terminal open. The launcher uses Node and the Mac's en0 address.
3. Scan the QR code in Preview with the iPhone Camera and open the link
   in Safari. If Xcode's Swift compiler is unavailable, use the printed URL.
4. Change `int step = 7;` to `int step = 9;`. Tap **Build and run**.
   Allow time for the first download. Check that all five stages finish.
5. Tap **Add 9** twice. Check for **Count 18**. Switch to another app,
   return to Safari and tap again. Check for **Count 27**.
6. Tap **Tap here first** in the counter, then **Open keyboard** below it.
   Type `x2cx`, delete the last `x` and press Return or Done.
   Look for **Matched** in the counter and **Keyboard passed** below it.
7. For a second build, change the step to 5. Two taps should give **Count 10**.
8. Press Control-C in Terminal when finished. The server also stops after
   20 minutes. Each launch creates a new URL and a dated file in `results/`.

If Safari reports a missing feature or reloads the page, keep the Mac
report. A stage start without a completion identifies the last reported
operation. It cannot establish why the page stopped. A screenshot can
preserve an error that appears only on the phone.

## Read the results

The Mac logs the UTC time, run number, event and integer measurements.
The page sends no source, keyboard contents or diagnostics. The server
serves only the listed kit files over local HTTP. Use the supplied test
program and keep the link private.

- `browser` reports support for Memory64, JSPI, WebGL 2, gzip and base64
  decoding in that order. One means available.
- `probe` runs x2c alone on a two-element List. A fresh worker translates
  the edited counter with the packaged helper. In Wave 17, the third
  worker loads the C toolchain to compile and link the application.
- Each completed stage reports elapsed milliseconds followed by exported
  Wasm linear memory sizes in bytes. The page displays MiB. These sizes
  exclude JavaScript and native allocations. They measure neither peak
  process memory nor live heap use. Do not add values across stages.
- `queries` reports the query count and whether the packaged helper ran.
  `bytes` gives the linked program size. `count` numbers button responses.
  Check the actual counter value on screen. `visible` records tab visibility.
- `matched` means the x2cui text field submitted exactly `x2c`. The browser
  handles corrections in one HTML field. On submission the test sends the
  completed line and Enter to the focused canvas field. This experiment
  does not implement live editing in arbitrary x2cui controls.

## Reproduce from the repository

Follow the browser build and UI packaging steps in the
[UI preview](../ui/README.md#build-the-local-experiment) through
`node experiments/wasm/ui/package.mjs "$d/assets"`. Then run the following
from the repository root. The default address is loopback.

```sh
node experiments/wasm/phone/serve.mjs "$d/assets"
```

For a portable copy, copy this directory outside the checkout. Put the
contents of `$d/assets` in a subdirectory named `try` beside the launcher.
Run `./Start\ iPhone\ Test.command --local` to test on the Mac alone.
With the site's Playwright dependencies installed, the optional check
uses the complete URL printed in Terminal.

```sh
node site/tests/phone-browser.mjs 'http://127.0.0.1:PORT/TOKEN/'
```

## What changed in Wave 17

For the supplied counter, the first two steps use only the translator,
its interfaces, the UI headers and the packaged helper. **Compile C**
now includes the first download of the C toolchain. Compare all five
times when assessing **Build and run**. A helper rebuild can still
require the tools during translation.

## Wave 16 results on the Mac

The updated kit includes the unit interfaces written by the Wasm compiler.
In Chromium the translator check used 48 MiB of linear memory, down from
184.38 MiB. The edited counter used 144 MiB, down from 265.50 MiB.
The separate helper still used 64 MiB. The counter made 232 compiler
queries, down from 3,575. The generated C and header matched Wave 15.

On the phone, compare the numbers under **Wasm memory and build details**.
If the interface archive is unavailable, x2c can still read the sources.
That route used more memory and made the original 3,575 queries on the Mac.
Physical iPhone results for these builds are still pending.

## Wave 15 results on the Mac

Chromium at 390 by 844 with touch emulation built both edited counters.
It passed the tap, keyboard, stop, edit, diagnostic and reset checks.
The translator alone reported 184.38 MiB. For the counter, x2c reported
265.50 MiB and the helper 64 MiB. Clang reported 25.69 MiB, LLD 60 MiB
and the running app 64 MiB. The linked counter was 2,262,168 bytes.

In a separate Chromium run, all 24 corrected submissions passed. Forwarding
individual edits had lost deletions when CUI processed Backspace before
new text in the same frame. The completed line also passed a simulated
submission in macOS WKWebView with a prebuilt, converted counter.

The Mac WebKit build lacked Memory64 and stopped at the feature check.
[Wave 14](../ui/apple/README.md) tested prebuilt exports on an iPhone.
On-device compilation, the iOS keyboard and resuming this page on the
physical iPhone remain unverified.
