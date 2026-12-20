# Install x2c web apps on iPhone

> Status: Initial flow staged at `928963a75`, installed IDE handoff at
> `cbbbb1358`. Offline development reached staging at `76195b8db`.
> Pass 3 adds a staging-only experiment. The physical iPhone result is open.

## Installed IDE on iPhone

Gary opened the IDE from its Home Screen icon. Open app replaced the IDE
without Safari controls even though the link already used a new window.
The player then had no visible path to Add to Home Screen.

### Pass 1. Hand the running build to Safari while online

- Give the IDE its own manifest with start URL and scope at `/try/`.
  Send new links and QR codes to the sibling `/app/` player. Keep the old
  `/try/app/` player and its worker for existing icons. Share one set of
  compiler assets and example binaries across both paths.
- In the installed IDE, offer Share when supported and always offer Copy
  link. Preserve the complete URL including edits or the file marker.
  Keep Save build available. A file transfer still needs the matching file.
- Exercise both scopes, original and edited builds, file transfer, QR,
  cancellation and offline player restart. Check the native sheet and
  browser controls on iPhone. Test the existing IDE icon and a freshly
  added one because iOS may retain the original scope.
- From the new icon, Run HP, select Install and open the app. Confirm the
  IDE is recoverable. If Safari controls are absent, paste the copied URL
  into Safari. Add the app to the Home Screen and open it online until
  Ready offline appears. Relaunch in airplane mode. Repeat with an edit.

### Pass 2. Develop offline

- Inventory editor, compiler, linker, SDK, source and runtime requests.
  Let users prepare the installed IDE online. Verify the full cache before
  showing readiness. Handle incomplete downloads and storage loss.
- Keep source and compiled builds locally. Support named programs and a
  local launcher. Evaluate importing saved builds into a prepared player
  through Files. Keep explicit Run and separate draft and running versions.
- Cold-launch in airplane mode, create, edit, compile, correct an error,
  run and reopen a new program without network access. Measure download
  size and storage on iPhone.

Gary selected local autosave, a separate last working build for each app
and verified replacement downloads. New app creates a single graphical
program. The browser saves edits to local storage. Only a running app's
ready event replaces the IndexedDB record. Run last build starts those
bytes without submitting or replacing the draft. Examples remain temporary.

The editor, SDK and dependencies used about 49 MB in the local Chromium
test. The worker checks integrity when installing and detects missing
entries when reopening Offline tools. An incomplete update leaves the
active worker in place. Close all IDE windows to activate a prepared update.

The existing player verifies a file against the build ID in its setup URL.
It cannot load arbitrary new builds from Files in a previously installed
icon. Keep that check. My apps provides offline launch inside the IDE.
Install can save the binary offline for later online setup.

### Pass 3. Test independent installation without connectivity

The staged `/flight/` scope contains the existing sandboxed player and a
separate setup page state. Preparing that state in Safari registers the
worker and checks the cached player files. It does not add an icon or
select a build. The IDE and Safari can have separate storage.

1. Online, open Offline tools in the installed IDE. Prepare or update it,
   then close and reopen the IDE if prompted. In regular Safari, open
   `/flight/` and wait for Safari player ready. Leave the tab open.
2. Turn on airplane mode and turn off Wi-Fi. Create a uniquely named app,
   change its greeting, run it and note its eight-character build number
   under Install. Save the binary in Files under On My iPhone. Use Share
   file if supported. Tap Copy link.
3. Paste into the prepared tab. Continue to file creates a local launch
   URL with the exact build ID. Select the matching binary. The player
   checks all digest bytes before running it. Tap Test offline reload.
4. Confirm the custom greeting. Use Safari Share, Add to Home Screen with
   Open as Web App enabled. Close Safari and the IDE. Open the new icon
   twice, closing it between launches. Keep both radios off throughout.
5. Record iOS version, build number, whether the system offered Add, and
   the first and second launch results. Look for the Home Screen label,
   the matching number and the custom greeting. A Safari tab, a blank
   icon launch or another file prompt is a distinct outcome. If prompted,
   test a second file import as recovery and record it separately.

In Chromium a prepared store reopened the saved build. A fresh disconnected
store could not fetch the shell. This control does not establish which
storage iOS will expose. No remote telemetry or upload is required.

- Use a minimal device experiment. Prepare the IDE online, disconnect,
  then build a previously unseen app. Test Safari handoff, Add to Home
  Screen, separate storage, worker availability and local file import.
- Require a new, distinct icon that starts the exact build offline after
  closing both IDE and Safari. Record the iOS version and each failed step.
  Distinguish a preinstalled launcher from a new installation. If blocked,
  keep offline launch available and defer independent installation until
  connectivity returns. Review evidence before choosing any native work.

## Outcome

Use Hodgepodge (HP) throughout. A visitor can run the app immediately,
discover how to add it to the Home Screen, and reopen the selected build
offline. Keep the same experience for independent web packages, x2cui web
exports and the IDE player wherever the steps are the same.

## Private review

- The browser exercises verify the original, encoded edit and file routes.
  A large edit forces file mode. Each route checks the QR against the link,
  downloaded bytes against the full build ID, the displayed short ID and
  filename, the first manifest and the offline restart. A different file
  is rejected. The failure, subsequent edit, undo, stale failure, Cancel,
  Restore and Stop cases check the running target and editor state.
- The player keeps the simulation running while the user retries registration
  or saving. The test delayed the save and then failed it before retrying.
  The Home Screen window reported readiness only after both operations
  succeeded. A browser tab cannot confirm another window's offline state.
- The exported web app passed installability, offline restart, file
  isolation and update checks for both incomplete and complete downloads.
- Tested with Chromium and a simulated standalone window. A loopback QR
  cannot transfer a build to another device. Physical iPhone timing,
  Safari installation, actual offline launch, VoiceOver, system gestures
  and keyboard checks require a reachable HTTPS preview and hardware.

## Ownership

| Owner | Responsibility |
| --- | --- |
| IDE session | Keep the Install command in the host toolbar. Determine the live program, draft differences and failed attempts. Emit `host-app` for the running program. |
| Install session | Handle the event in `site/src/components/Ide.astro`. Own the dialog, `site/scripts/ide-host.mjs`, transfer instructions, setup and recovery in `examples/ide/app/`, and shared packaging and wrapper presentation. |
| App session | Own HP, shared example controls, simulation, in-app help and guest layout. Preserve the integrated keyboard, sizing and Expand/Restore behavior. |

The handoff occurs when the IDE dispatches `host-app`. Preserve
`event.detail === frame.program`. A failed or cancelled replacement leaves
the running program available. Stop, guest exit or changing files can
remove it. Never compile a draft for Install.

### Agreed I8 handoff

The IDE owns both facts. The IDE session wires steps 1 and 2 and
owns both IDE browser exercises. The Install session wires step 3. Read both
values at the moment the user chooses Install in `examples/ide.x`.

| Event field | IDE expression | Meaning |
| --- | --- | --- |
| `draftDiffers` | `previous` | The editor source differs from the running source. |
| `buildFailed` | `status == "Failed"` | The IDE reports a failure for the current draft. |

1. Pass `ide_host(previous, status == "Failed")`. Update the declaration
   and native stub in `examples/ide/host.h`. Convert the two integer flags
   to booleans in `examples/ide/host.c` and pass them to `hostApp`.
2. In `examples/ide/compiler.mjs`, use `Object.assign` to attach both
   fields directly to the existing `host-app` event before dispatch.
   Leave `detail` and the program object unchanged.
3. In `site/src/components/Ide.astro`, pass `event.detail`,
   `event.draftDiffers` and `event.buildFailed` to `showHost` in that
   order. Use the flags only for dialog text. Do not recompute them.

Editing after a failure clears `buildFailed`. Undoing that edit does
not restore the failure. A failure from an earlier draft and a cancelled
build also leave it false. Undo to the running source clears
`draftDiffers`. Keep the two facts independent.

## 1. Shorten the path to installation

Keep the existing Install action. In **Install on iPhone**, show the
running title and short build ID. Explain when the draft differs or the
current draft failed to build. Use the same running bytes for the QR target, direct
link and download. On the phone put the direct link first. On desktop
make the QR code easy to scan. Explain when the URL is unreachable.

| Running build | First action and recovery |
| --- | --- |
| Catalog HP | Open the build directly. |
| Small edit | Preserve the encoded edit. Explain the trust decision and online rebuild before the user chooses Build and open. Keep file fallback. |
| File transfer | Lead with Save build. Include the short ID in the filename and setup page. Explain transfer to Files and selection from the installed app. The link alone cannot supply the program. |

Preserve the first dynamic manifest during parsing, including the exact
launch URL, query and fragment. Keep the full digest for verification.
Keep the sandboxed guest independent of the IDE after launch.

## 2. Share the installation guidance and offline feedback

Use `tools/app-package/home-screen/bundle.mjs` and `install.js` for both
Node and browser exports. Keep the existing head marker and optional
status output. Offer an opt-in Install control in arbitrary HTML. Supply
it in the generated x2cui web document. Keep the IDE control outside the
guest. For a paired website put guidance on the containing page and verify
the icon launches the packaged URL. Keep a direct package link available.

Show a dismissible sheet with the existing name, artwork and illustrated
steps. Show Share directly or through Page Menu, Add to Home Screen,
Open as Web App if needed, then Add. Explain how to find a missing action
and how to reopen in Safari from an embedded browser. Let experienced
users use Safari directly. Offer the browser's own prompt when supported.
Reuse existing QR generation for desktop links where practical.

Keep help reachable after the player hides its setup page. Suppress
installation prompts inside frames and in standalone mode. Keep required
build selection and recovery available there. Support keyboard dismissal,
focus return, readable text, dark appearance and reduced motion.

### When to say Ready offline

`site/scripts/ide-apps.mjs` packages the player
before writing individual programs. Worker activation covers the packaged
files. The player separately saves verified bytes in `ide-builds` after
guest startup. The previous status could report success before the build save finished.

- For a self-contained package, keep the existing worker readiness check.
- For the player, wait for both the active offline package and the exact
  running build to be available locally. Reuse a verified cache hit or
  await the existing save. Either operation can finish first.
- Confirm readiness in the Home Screen window. Explain the first online
  launch in Safari. Never assume Safari's saved files transfer.
- Keep failures visible. Retry the failed operation without discarding
  the running simulation. Preserve matching-file recovery and distinguish
  executable availability from saving user documents.

## 3. Refine standalone launch and interaction

Reuse the current names, icons, theme and standalone display. Match the
initial background to the application, avoid blank flashes and keep errors
and notices reachable. Preserve the player's existing safe-area insets.
Check the generated document in `wasm/ui/export.mjs` separately. Apply
insets once and keep the canvas sharp and correctly mapped after rotation.
Preserve file restoration and saving feedback in `wasm/ui/web-runtime.mjs`.

Exercise HP's compact and expanded controls, parameter scrubbing, typed
values, keyboard dismissal, focus, scrolling, touch targets, animation and
resume. Check VoiceOver, larger text and system gestures. Fix wrapper
issues at their source. Refer reproduced widget issues to the toolkit
owner before changing shared semantics. Preserve app-defined persistence.

Defer custom icon generation, update policy changes, version management,
permanent storage guarantees, native hosts and App Store packaging.

## Verification after approval

1. Record the integrated HP baseline on iPhone. Compare the same device,
   build and network for package bytes, first visible content and first
   usable interaction. Check direct and paired installation before relying
   on a guide URL.
2. Extend the existing IDE and host browser exercises for all three
   transfers. Check event identity, both flags and dialog text after
   failure, further edits, undo, a stale failure and cancellation. Check
   that Stop removes the target. Match the link, QR, downloaded bytes
   and first manifest to the live build.
3. Exercise the shared package and browser ZIP paths with HP. Check
   standalone and embedded suppression, retry, offline restart and existing
   update behavior. Preserve multi-file deferred activation and embedded
   single-document activation.
4. On a physical iPhone install each transfer type. Launch online from
   the icon, wait for readiness, close the app, disable networking and
   relaunch. Establish the selected edit is present. Check portrait,
   landscape, keyboard, backgrounding and accessibility. Report device
   results separately from simulated browser checks.

## Plan review

Trust the IDE's running selection, the packager's identity and integrity
checks and the player's existing digest comparison. Reuse the existing
transfer methods, worker and build cache. Replace duplicate Safari prose
with shared guidance. Coordinate the two readiness results to prevent
premature success. Keep browser operations in the existing JavaScript
hosts and HP controls in ordinary x2cui code.

No new validator, cache, package format or recurring gate. Exercise a
wrong file to preserve rejection of a different build. Delay and fail the
build save and worker setup independently to prove success cannot mask
missing offline resources. Show the failed step and retry action so the
user can recover before disconnecting.
