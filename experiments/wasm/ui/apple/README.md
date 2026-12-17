# Wave 14. Run an exported x2cui application on Apple devices

Safari 27.3 on a physical iPhone ran the edited counter with its original
Memory64 program. The converted counter also worked. On macOS 27.2.1,
WebKit still required the [conversion](../export.md#wave-13-run-on-webkit-without-memory64)
for this program.

## What changed in the browser export

The iPhone compiled the original Wasm. Emscripten 6.0.13 then rejected
Safari in the generated JavaScript, before calling the program. Its
Memory64 version table lists Safari as unsupported. The [UI packager](../package.mjs)
now explicitly requests `-sMIN_SAFARI_VERSION=270300` for the Memory64
bindings. Emscripten still emits a compatibility warning. This version
is the one tested on the phone. Earlier Safari versions remain untested.

The counter's Wasm SHA-256 stayed
`43a21c302153fc0a20e2bade0232392f15458e316b4f171bc6bf545ed9782ce7`.
The change affected only the JavaScript bindings. The four stock examples
also retained their [Wave 11](../../wave11.md) Wasm hashes.

## Try it

1. Rebuild the [UI package](../README.md#build-the-local-experiment).
   In Counter, change the heading to **Edited counter** and the button
   to **Add seven**. Replace `clicks++;` with
   `{ clicks += 7; printf("Count %d\n", clicks); }`.
   Compile and export the application.
2. To compare formats, also run the [conversion](../export.md#wave-13-run-on-webkit-without-memory64).
   Give the files distinct names. For a Safari test, open the two files
   from a test server reachable by the phone.
3. Tap **Add seven** twice in each. Switch apps, return and tap again.
   Check for 7, 14 and 21. A reload starts a fresh program.

## Package a native app

Copy this directory outside the checkout. Put one or more trusted exported
HTML files next to [Player.swift](App/Player.swift) in the copy's `App/`
folder. Open `Player.xcodeproj` in Xcode and select the Player scheme.
The target includes files in that folder automatically. One export opens
directly. With several exports, choose one by filename.

The SwiftUI window displays the application in WebKit. Swift reads only
the selected HTML into memory. The WebKit data store is temporary. The
app bundles no x2c compiler, SDK, web server or native x2cui library.
WebKit still has to support the features required by the selected export.

The Mac target uses App Sandbox. With the outgoing connections entitlement
absent, the sandboxed WebKit view stayed blank even for in-memory HTML.
Adding that entitlement allowed the same view to run the counter.
The app therefore has permission to use the network. Use trusted files.

The project targets macOS and iOS 26 or later. For a build without device
signing, run this command in the copy with a configured Xcode installation.

```sh
work=$(mktemp -d /tmp/x2cui-player.XXXXXXXX)
xcodebuild -project Player.xcodeproj -scheme Player -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$work" \
  CODE_SIGNING_ALLOWED=NO build
```

For a physical install, use a development team and a unique bundle ID
in your copy. The project specifies neither a team nor a signing identity.

## Checks on December 13, 2026

- Safari on iOS 27.3 loaded the two counters in separate frames on one
  local test page. Both printed 7 and 14 from touch input. The page was
  hidden for 13 seconds. After returning, both printed 21 without a reload.
- The [optional browser test](../../../../site/tests/try-browser.mjs) opens
  the downloaded file twice offline in Chromium. The second run uses a
  Safari version string to exercise the generated version check.
- A sandboxed Mac test harness hosted the same SwiftUI views offscreen.
  It opened all five converted files from the list. The edited counter
  printed 7 and 14 across a resize from 820 to 390 points wide. The
  single-file version passed the same input check. The Memory64 counter
  reported `Memory64 is not enabled` in the Mac view.
- Xcode 27.2 built arm64 bundles for macOS, iPhone and iOS Simulator.
  Each of the ten HTML files in the comparison builds matched its input
  byte for byte. The single-counter builds had the following sizes,
  summed across files inside each Release bundle.

| Target | Converted HTML, bytes | Entire app, bytes | Additional bytes |
| --- | ---: | ---: | ---: |
| macOS, signed locally | 1,440,135 | 1,560,643 | 120,508 |
| iPhone, unsigned | 1,440,135 | 1,571,157 | 131,022 |

These are file sizes. WebKit process memory was not measured. The phone
test covered Safari only. Developer Mode was off and the Mac had no
simulator runtime. The native iPhone app, software keyboard input, and
recovery after iOS discards a page remain untested.
