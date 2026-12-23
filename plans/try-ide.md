# IDE for The Computational Beauty of Nature

> Status: The five workspace passes and initial Install flow reached staging
> at 928963a75. The installed IDE handoff reached staging at cbbbb1358.
> The prepared IDE can create, compile and run local apps offline.
> Open each new Home Screen app online once before using it offline.
> See [the three iPhone passes](try-install.md#installed-ide-on-iphone).
> The review record below supersedes the original staging proposals.
> The IDE left this repository for the separate x2c.build project on
> 2026-12-22. See [x2c-build.md](x2c-build.md). Its paths and `/try/` below are
> historical, and links to its files name the last commit that held them.

## Outcome

Choose an example, run it explicitly, experiment with the source and recover
from mistakes without losing the running simulation. Install must identify
the actual running build. Preserve the full workflow on phones and tablets.
Inspect generated C and headers from the filename menu.

Focus this work on the 39 Nature examples. Preserve existing Classic links,
other examples, console input, native preview and builds without the optional
UI SDK. Do not redesign those flows or remove their existing support.
Keep session edits useful while exploring. Make no promise of durable work,
offline availability, updates or compatibility across prototype revisions
until the corresponding offline work has been verified.

## Original staging evidence and limits

The staging review used isolated Chrome sessions at 7432b4b44e70. At 1366 x 768 the editor
showed about 19 lines, the mostly empty build pane occupied about 175 pixels,
and output was about 410 pixels wide. At 390 x 844 the editor had about
136 pixels left beside the explorer and the Run button crossed the right edge.

- The build log reported 4,533 ms for the first hp.x build and 1,442 ms for
  an edited build. In the warmed session foreach.x took 1,338 ms to build.
  An unchanged rerun took 2 ms total. These individual observations exclude
  some presentation work and do not establish a performance target.
- Reload discarded the draft. After a failed edit the previous app still
  animated and Install produced the previous link. A fresh phone-sized
  Chrome session rebuilt the ILL edit and displayed the changed animation.
- Inserting `oops ` before the enum on line 7 of the reviewed hp.x twice
  produced `x2c: uncaught <bad-arg>: operation Map` and `Aborted()`.
  Prefixing the same declaration with `@` produced a located diagnostic.
  Removing the declaration produced errors in hp.c.
- A held Control+Enter reran foreach.x. Command+Enter inserted a newline
  and Command+F did not open editor search in automated Chrome on macOS.
  Check real keyboard events before assigning cause. The accessibility
  snapshot exposed little of the canvas interface.
- Gary reports that development worked on his iPhone. No physical iPad or
  iPad simulator was available here. In touch-enabled Chrome at 1180 x 820,
  tapping Run launched Hodgepodge. After resizing to 820 x 1180 the running
  app appeared below the source and log. This checks layout and launch only.
  Safari, iPadOS keyboard input and actual device rotation remain unverified.
- Physical iPhone setup, Home Screen relaunch, offline use, file transfer,
  assistive technology, IME and the complete editing checklist remain to
  be verified. The app experiments below are candidates except where noted.

## Ownership and order

| Owner | Owns | Boundary |
| --- | --- | --- |
| U. x2cui and its CUI dependency | Reusable editing, input, focus, drawing and access to widget state | No example IDs, compile actions, install policy or app-specific controls |
| I. IDE and site | Workspace, example presentation, source, browser compiler adapter, output placement and transfer from the IDE | No guest simulation state or second text editor |
| A. Applications and common app capabilities | Guest controls, simulation behavior, responsive guest layouts and authoring accurate experiments | No manipulation of IDE panes, draft storage or compiler workers |
| C. Compiler | Reproduction and correction of an unlocated internal failure | Independent of UI recovery and diagnostic display |

### Delivery sequence

1. **Pass 1, workspace (I5, I7a, D10 and part of I4).** Keep the compact
   design approved in browser review. One active file, sidebar history
   and filter, three dividers, collapsible Build and Output, 36 px toolbar,
   code icon and borderless minus/value/plus ghost buttons. Cursor position
   belongs on the right of the 28 px Build status bar. Phones retain the
   compact Code / Output / Build switcher. Check navigation, filter focus,
   dividers, rotation, app focus and error recovery. Treat physical keyboard
   and device checks separately from headless viewport tests.
2. **Pass 2, execution (I1-I3 and the IDE side of I8).** Distinguish the
   draft, submitted source and displayed program. Keep a live guest and
   its Install target through failure or cancellation. Only Stop, switching
   files or guest exit ends it without a successful replacement. Test
   cancellation during translation and guest startup, retry, undo, edits in
   flight, terminal input and the old frame closing. Keep the current
   transfer mechanism. Diagnostics, the CUI log and Problems shipped early
   on the private branch. Additional editor affordances belong to Pass 4.
3. **Pass 3, latency (I4).** The private preview prepares the graphical
   translator, keeps Run explicit and skips C tools for executable reuse.
   See I4 for the before and after measurements and resource cost.
4. **Pass 4, editing (I7 and I10).** Inspect generated C and headers,
   navigate diagnostics, improve Find and keyboard editing. Route only
   reproduced shared issues to U1-U3. C1 remains independent.
5. **Pass 5, fit and finish.** Independently review the running workspace,
   mobile layouts and editing behavior. Correct IDE issues and verify the
   live build offered through Install. Stop for private review.
6. **Install experience last.** The separate install session owns the
   dialog, transfer instructions, setup, player and standard wrapper UX
   after the IDE and app work settle. Preserve the host-app event and
   running program identity for that handoff. I6 and landing-page work
   are outside this sequence.

### Integration record

- The private workspace through 27906eee1 includes the toolbar, compact
  phone switcher, editor, session drafts, history and Build panel.
- Integrated the app session through 677cbc3, including 678c39f72. Its
  shared chrome and SDK support cover all 39 CBN examples. The guest owns
  its bottom-right Expand/Restore action. The IDE owns layout, zero-size
  hiding and frame identity. Preserve the F6, Tab and Escape handoff.
  The app session retains guest and SDK ownership.
- The combined private preview uses matching SDK and player assets from
  the app session. All 39 CBN source entries matched the integrated files.
  The IDE shell, workspace build and compiler adapter are local to the
  IDE review. This was a focused preview, not a full site rebuild.

### Private acceptance record

- **Pass 1.** Checked sidebar and collapsed history, branching, caret and
  scroll restoration, case-insensitive Filter, Enter, Escape, and empty
  results. Fixed reveal for offscreen selections. Exercised the three
  dividers, including fast dragging across live output and keyboard reset.
  Verified Hodgepodge and Lorenz expansion, F6 and Escape in Hodgepodge,
  the phone switcher, portrait stacking and landscape split. A current
  phone source error opens Code at its location with a one-line message.
  The CUI Problems view remains available in Build.
- **Pass 2.** Cancel stops workers and removes the pending frame. Stop
  also closes the live frame and terminal input. The adapter compares
  draft text with the source used for launch or diagnostics at edit,
  restore, failure and launch boundaries. Install always takes frame.program.
  Undo to the running source clears the mismatch. Typing while building
  preserves the next draft. The source toolbar offers Cancel during work.
  Output provides Stop when the source command has another purpose.
- **Pass 4.** The filename menu selects source, generated C or header.
  Generated views use the standard read-only code editor. Run still submits
  only the source. The last translation remains available after a C error.
  A different draft shows Previous translation. Changing examples discards
  the translation. Selecting a view keeps the same guest and file history.
  The compact phone switcher remains in place. Checked 320 x 568, 390 x 844,
  844 x 390 and desktop layouts. A deliberate undeclared identifier opened
  hp.c at line 8. Keyboard help hides the live iframe until dismissal.
- **Editing.** The IDE uses CUI search, input, ghost buttons, selection,
  goto and normal editor undo. Enter advances without editing the source.
  The replacement row edits one match per command. Each field accepts one
  line up to 239 UTF-8 bytes. Case folding is ASCII. Non-ASCII bytes count
  as word characters. Line numbers, tab width and layout reset are local.
  Soft wrap, grouped Replace All, toggle comment and an x2c highlighter
  remain U2 candidates. Keep C highlighting for now. No toolkit API added.
- **Memory sample.** In touch-emulated Chromium at 390 x 844, hp.c was
  39,497 bytes and hp.h was 2,228 bytes in UTF-8. After garbage collection,
  the page's used JS heap measured 5,897,748 bytes with source selected,
  5,918,364 with C and 6,063,260 with the header. These are three snapshots
  with a live guest. They do not isolate the cost of the views or measure
  device memory. The IDE allocates one generated text buffer on demand.
- **Pass 5.** Three independent reviews covered desktop CUI composition,
  narrow screens and keyboard behavior. Reproduced and corrected clipped
  Cancel labels and hidden carets when the viewport shrinks. At 320 x 280,
  the caret on line 17 remained visible before the next keystroke. Below
  360 px a cross cancels a pending build. Long filenames can truncate in
  the heading. The menu gives the full name.
- **Editor checks.** Aligned menu labels and suppressed tooltips over open
  controls. Go to line shows the valid range and rejects malformed text.
  Refining a query after Enter edits Find. Escape returns to the source.
  Browser editing uses x2cui AppMenu commands without another visible menu.
  In isolated Chromium, selecting, cutting and pasting the entire HP source
  preserved all 6,716 bytes. Verified undo, redo, indent and outdent.
- **Install boundary.** Confirmed the event offers the same running program
  after failure and restoration. The IDE now sends `draftDiffers`
  and `buildFailed` on the event while preserving `event.detail === frame.program`.
  The dialog describes the live build and warns about excluded edits.
  See [the Install integration record](try-install.md#original-private-review) for
  browser coverage and device limits.
- **Checks.** Used the optional IDE and host browser exercises and native
  offscreen build. Additional Chromium probes delayed translation and
  guest startup, simulated a launch error and old guest exit, checked
  stale diagnostics and compared transferred bytes. The combined tests
  sample CBN programs. The app session owns the full collection sweep.
- **Limits.** Touch emulation and smaller viewports cannot establish
  physical keyboard, software keyboard, Safari, iPadOS or Home Screen
  behavior. Check those separately. Wider editor accessibility remains open.

## Approved workspace decisions

- **D10. Switching files stops execution.** Selecting a different file
  through the tree, Filter, Back or Forward stops the current program,
  pending build and terminal input. Preserve each draft, caret and scroll.
  Returning to a file requires Run. The mockup's automatic resumption was
  for demonstration only. Selecting the same file or changing the layout
  does not stop execution.
- **D1. Editing preserves the live application.** Change Stop to Run changes.
  Keep the running version interactive until its replacement reports ready.
  Failure or Cancel leaves it in place. Explicit Stop ends execution.
  Identify the actual running version when installing after a failed or
  cancelled edit. Keep Stop accessible through the running app's host
  status and a keyboard command when the source button has another action.
- **D2. Session edits only for this prototype.** Keep existing in-memory
  edits on file switches. Defer the earlier cross-session autosave design,
  catalog migration and recovery policy to a durable editor. No saved-work
  indicator or guarantee. Do not introduce deletion of existing user data.
- **D3. Explicit Run.** Select Hodgepodge on first entry unless a Nature
  example is specified. Never implicitly translate or launch the selected
  source on load, selection, typing, history navigation or rotation.
  Investigate preparing reusable compiler resources independently in I4.
- **D4. Full mobile development.** Preserve editing, compilation, error
  navigation, execution, generated views and the installation entry point.
  Adapt the layout to available space. Do not substitute a viewer on phones.
- **D5. One collection.** The featured collection is The Computational Beauty of Nature. Reuse current membership and order.
  No general catalog system, collection picker or new publishing format.
- **D9a. No original-program workflow.** New, Duplicate, Rename, project
  storage, export bundles and Continue locally are outside this prototype.
- **D9b. Generated code is visible.** Use the existing editor header for
  source, generated C and header selection. See I10. These are views of
  one example, not independently open documents.

- **D7. Keep and polish existing installation.** Identify the running
  build and explain the applicable iPhone transfer steps. Preserve the
  existing player and compatibility with earlier links. Defer custom names and icons,
  updates, version management and durable offline guarantees.

### Conditional design reviews

- **D6.** Use existing shared operations first. Discuss a public widget API,
  CUI patch or browser text integration only after a reproduced gap. Include
  native and Wasm users, accessibility effects, compatibility and costs.
- **D8.** Keep QR encoding and internal file compatibility. Revisit a versioned
  format only if measurements show that common edits need file transfer.
  Preserve older links and assess scan reliability and source disclosure.

## U. Shared x2cui work

Start with [the input contract](../docs/src/guide/x2cui.md),
[package methods](../packages/x2cui/src/x2cui.x),
[the editor scene](../packages/x2cui/examples/scenes/tools.x) and
[the pinned CUI profile](../packages/x2cui/PROFILE.md). Separate behavior
in the dependency from generated x2c methods and browser event delivery.
Do not hand-edit generated bindings or add an IDE-specific widget fork.

### U1. Input routing and editing fidelity

1. Exercise the same small text field and code editor in the tools scene
   and the IDE. Compare native and Wasm, quick taps and held modifiers,
   focus changes, key repeats, committed text and clipboard operations.
2. Follow events from the platform through ordered dispatch. Follow the
   book's component-first routing, then active host scope and eligible
   shortcuts. A handled key must not also insert text or repeat after focus
   changes. Preserve ordinary Enter, Tab traversal and release tracking.
3. If only the IDE fails, fix I7. If the independent scene fails, identify
   the smallest shared correction. Respect capture lifetimes and the
   existing clipboard rule that Cut removes text only after acceptance.
4. Verify with the existing component input examples and browser-cut cases
   where applicable. Try macOS Command, Windows/Linux Control, non-US
   layouts, composed text and paste near capacity. Check native consumers
   before changing browser and native modifier mappings together.

### U2. Editor capabilities

Inventory each behavior in the pinned widget before proposing additions.
The package already exposes code_editor_goto, code_editor_select and
code_editor_find. Verify their ranges, direction, selection and indexing
with multibyte text. Supply actual limitations to I2, I6 and I7.

- First address incorrect selection, drag autoscroll, double-click words,
  gutter selection, word/document motion, horizontal scrolling, caret
  visibility, multiline paste and coherent undo/redo. Verify that editing
  one document never applies another document's undo history.
- Next assess grouped replacement, selected-line indent/outdent, preserving
  selection across comment toggling, indentation after Enter, bracket
  matching and optional pairing with closing-delimiter skip. Keep language
  choices in the caller where the capability is generic.
- For diagnostics and search assess existing range styling, gutter marks,
  occurrence highlights and navigation. Add only missing operations with
  concrete callers. Distinguish point locations from ranges. Check wrap,
  tabs, zoom, long lines, font changes and clipped text.
- Lower priority conveniences include guides, duplicate/move line, select
  line, copy line without selection, context menus and distant delimiter
  feedback. Check existing behavior before scheduling each change.

For D6, compare a caller composition, an upstream CUI change and a package
patch for each real gap. Name affected tools, text fields and platforms.
Measure idle frames, typing and memory on a large sample. Do not introduce
per-frame full-document scans or per-widget allocations without evidence.

### U3. Reusable visual and accessibility support

Inspect existing focus rings, hover help, shortcut labels, splitters, tab
order, cursor feedback, text scale, themes and high-contrast states in
the component scenes. Fix shared failures there. IDE labels and pane
geometry belong in I5. Guest action choices belong in A2.

Probe an actual screen reader, keyboard-only navigation, zoom, IME and
touch text entry. If the platform cannot expose editable text or semantic
controls, bring options to D6 with event ownership, selection synchronization,
focus restoration and costs across applications. Preserve direct Classic URLs without adding a workspace link.
Do not promise accessibility from a canvas label or duplicate editable
document state in the browser. Update the book for approved public changes.

## I. IDE work

Primary sources are [ide.x](https://github.com/gwf/x2c/blob/d7d518d82/examples/ide.x), [host.c](https://github.com/gwf/x2c/blob/d7d518d82/examples/ide/host.c),
[host.h](https://github.com/gwf/x2c/blob/d7d518d82/examples/ide/host.h), [compiler.mjs](https://github.com/gwf/x2c/blob/d7d518d82/examples/ide/compiler.mjs)
and [Ide.astro](https://github.com/gwf/x2c/blob/d7d518d82/site/src/components/Ide.astro). Keep browser resources in
the adapter and document editing in the workspace. Preserve native stubs
for browser-only operations and keep the existing event producers and
consumers aligned.

### I1. Separate draft, attempt and displayed result

Replace the latched changed flag and the overloaded edited_since_run
decision with comparisons at actual edit, restore, selection and launch
boundaries. Compare current text with the original for the filename marker.
Use the submitted source for diagnostics and the displayed program's
source for output freshness. Reuse the adapter's existing source strings.
Avoid copying the draft across Wasm on each drawing frame.

| Event | Expected behavior |
| --- | --- |
| Open untouched example | Show Run. Offer Restore original only after an edit. |
| Edit, undo or restore | Recompute modified and output indicators independently. Undo to original clears the marker. Restore may still leave an older app visible. |
| Start build | Keep existing output. Show progress. Changes typed while building belong to the next attempt. |
| Translation or compilation fails | Expand the first useful error. Label any retained output Previous build. Leave a live app interactive. |
| Replacement compiles but fails to initialize | Keep the old frame and installation target. A compiled executable alone does not establish a successful launch. |
| READY or console LAUNCH | Update the displayed version. Clear console output only on launch. If newer edits exist, offer Run changes. |
| Unchanged rerun | Reuse the executable for the same input and source. Restart once. |
| Cancel | End only the pending attempt. Keep the previous live frame, its state and its Install target. If nothing was running, return to Run. |
| Stop | End execution and pending work. Clear live installation and terminal input state. Preserve the draft. |
| Switch files | Stop as above, clear the prior result and restore the selected document. Back and Forward never launch a program. |

Use frame.program as the sole install target. Keep the previous frame
until the replacement reports ready. Check editing during build, cancellation
while a frame initializes, a guest closing during replacement and returning
to the previous source. Cancel removes only the pending frame.
Stop removes both frames. Ignore late
worker and frame events from a cancelled attempt. Verify that a compiled
but cancelled replacement cannot become the Install target. Preserve terminal Send,
empty line, EOF, exit status and the distinction between UI logs and stdout.

### I2. Diagnostics and recovery

- Keep the complete original log. Lead with the first actionable message,
  error count and Go to line. Use the adapter's existing location extraction
  for the selected source. Prefer compiler-provided locations where available.
  Extend to next/previous and clickable entries without parsing the same
  message again in the widget.
- Navigate on explicit failure only if the current draft still matches the
  submitted source. Mark the point or proven range using U2. Clear stale
  decorations on edit. Do not move focus away from newer typing.
- Identify generated C errors by their actual filename. Offer the matching
  generated view from I10 when available. Never infer an x2c line from a
  generated line. Keep secondary diagnostics expandable.
- Distinguish download, translator, compiler, launch and program exit
  failures using available stage and error events. For an internal failure
  preserve the source, show Retry and Copy diagnostic and keep technical
  details. A failed connection must not implicate the user's source.
- Exercise the three hp.x cases above, a later edit before failure, an
  intentionally unavailable resource and a successful corrected rerun.

### I3. Session edits and Restore original

Reuse the existing per-example source buffers. Keep edits and editing
position while navigating in this page. Reload may return to the published
example. Do not display Saved locally. Make the temporary nature of edits
clear without adding a permanent banner. Preserve the existing edit capacity
diagnostic. Keep Restore original distinct from restarting the running app.

### I4. Toolbar, build feedback and timings

**Private implementation.** The status bar reports the active phase.
The log records elapsed time to translation, C compilation and linking
durations, total build time and time from guest creation to its ready signal.
Translation time includes any remaining translator setup. The C toolchain
can load concurrently. A ready signal precedes visible output. Retry uses
the same explicit action after failures without a located diagnostic.

**Preparation policy (D3).** [The IDE adapter](https://github.com/gwf/x2c/blob/d7d518d82/examples/ide/compiler.mjs)
uses the existing [translator](../wasm/editor/translate.mjs) warm request.
It carries the example path and fixed SDK configuration. Only Run submits
draft text. The worker can prepare the compiler, interfaces and fixed
x2cui import. It cannot run an example from the warm message.

- Give the first graphical workspace 500 ms after its first draw. Prepare
  if visible on a non-touch browser unless it reports 4 GB or less memory.
  On touch and lower-memory devices, wait for the first graphical edit.
  Skip preparation on reported Save-Data or effective 2G/3G connections.
  These are browser hints. Unknown connection speed does not block loading.
- Run cancels the timer or reuses the pending worker. Stop and file changes
  discard pending work. A different file may need a fresh load. A failed
  warm load leaves the ordinary Run path available. Never change the
  visible result for background work. No landing-page or Classic change.
- Keep [the C toolchain](../wasm/editor/execute.mjs) on demand. A cached
  graphical restart opens the module directly. A cached terminal restart
  needs an execution worker but does not request C toolchain preload.

**Local measurements.** Compared e42f0ee34 runtime with Pass 3 in the same
private preview. The only intervening commit before Pass 3 was an app plan.
Each cell is the median of three fresh Chromium processes at 1280 x 800
on localhost with the same HP source, SDK and unthrottled server. Measured
from Run mouse release to the first animation frame after a guest WebGL
draw with the iframe visible. These small local samples do not establish
network, phone or production performance.

| Hodgepodge, elapsed ms | Before | Pass 3 |
| --- | ---: | ---: |
| Run as soon as the editor draws | 2524 | 2448 |
| Run after 1.6 s reading | 2571 | 1720 |
| First run 1.6 s after adding one space | 2502 | 1687 |
| Rebuild after adding one space to the running source | 1267 | 1234 |
| Stop and run unchanged | 122 | 76 |

Separate trigger trials used a warm request on first edit or at the first
idle callback. The edited-first case took 1722 ms with first-edit preparation.
The reading case took 1787 ms with immediate idle preparation. The selected
policy delays desktop preparation to let immediate Run take precedence.

For the reading case, the translator returned at 1182 ms before and 349 ms
after. The executable arrived at 2417 ms and 1566 ms. The editor's first
draw followed by an animation frame took 252 and 280 ms from navigation.
This is a proxy for availability. The longest pre-Run animation-frame gap
was 82 and 79 ms. No material change in immediate Run or rebuild latency
is established by these three samples.

- Summed response Content-Length values, excluding protocol overhead.
  Before Run, the page used 2.58 MB before and 14.48 MB after. Through
  first output both used about 48.69 MB. The full sequence through a
  restart used 83.35 MB and 49.58 MB, with a 950 ms observation window
  after restart. The old restart requested C tools unnecessarily.
- Sampled total Chromium renderer RSS every 180 ms. Median pre-Run samples
  were 146 and 392 MiB. Median sampled peaks through first output were
  1102 and 1052 MiB. Across the full sequence they were 1434 and 1113 MiB.
  RSS includes other renderer allocations and can miss brief peaks.
- The IDE and host browser suites and native offscreen build passed.
  Separate probes held the compiler request across an edit and Run, switched
  files during preparation, simulated an unavailable compiler, retried,
  and checked touch and Save-Data. One warm translator handled overlapping
  Run. No draft submission, executable launch or iframe occurred before Run.

### I5. Rebalance the workspace and remove stacked controls

**Observed on staging.** At 1366 x 768 the idle source area was about
700 x 465 pixels, only 31 percent of the viewport. The file path, selected
tree row and tab all identified hp.x. The left rail consumed a full column
for two buttons. The editor and empty output had different top edges.
Opening 13 examples produced two tab rows. Starting Hodgepodge put Run
and Stop above Install and Expand, then the guest's own controls below.
Expand retained both host rows even with the editor hidden.

**Selected desktop layout.** One document is active. The sidebar and
navigation history replace document tabs. Remove the file close button,
the x2c Explorer label, collapse chevron, activity rail, global toolbar,
global footer and generic overflow button. Align each heading with its pane.

```text
[Sidebar] <- -> [Filter] | <> hp.x        - 15 +       Stop | Hodgepodge  Install
-------------------------+----------------------------------+---------------------
 CBN                     |  1  // Hodgepodge machine        | [guest controls]
   hp.x                  |  2                               |
   lorenz.x              |  3  import "x2cui" with App, Ui;| [live application]
   mandel.x              |----------------------------------|
                         | v Build  1.44 s      Ln 7, Col 33|
                         |   Translating ...                | [palette]   [Expand]
```

With the sidebar hidden, the first three controls stay in place.

```text
[Sidebar] <- -> | <> hp.x                  - 15 +       Stop | Hodgepodge  Install
------------------------------------------------------------+---------------------
  1  // Hodgepodge machine                                  | [guest controls]
```

1. Use a standard split-rectangle sidebar icon at top left, followed by
   history arrows. Keep Filter in the same header when visible. When
   collapsed, hide Filter, the file tree and its divider. Move the filename
   beside Forward with a short separator. Extend code and Build to the left
   edge below the controls. Retain normal line-number padding only. Keep
   the app edge fixed. Keep cursor position below the source and Run/Stop above it.
   Preserve the independent Classic startup fallback.
2. Use one contextual execution button. Offer Run when idle, Cancel
   during a build and Stop while running unchanged code. For newer edits
   offer Run changes while labeling the previous result. Keep Stop
   available as specified in D1 without a second permanent toolbar button.
3. Keep Install prominent in the IDE beside the actual running version.
   Every graphical app supplies the single Expand/Restore control in its
   own chrome at bottom right after the palette. The IDE owns the
   actual layout change. Save the pane geometry and focus, resize the same
   frame and report the observed state back to the guest. On Restore,
   return to the previous layout. Handle rejected requests, resize, guest
   exit and host-initiated return without leaving the control out of sync.
   No duplicate IDE Expand or Split button. See A2 for other hosts.
4. Use the Build heading itself to open or close details. Show a compact
   success summary. On failure open details to the first useful error,
   keep the editor visible and let the visitor resize or dismiss details.
   Do not cover terminal input. Preserve an explicit user choice to keep
   the log open. Closing details must not clear it.
5. Remove the extra Run button proposed for the introduction. Point to the
   existing Run action. Keep the experiment and source jump brief. Make
   Output collapsible so a visitor can use the available width for source.
   Provide a visible way back and restore the last width on Run. Hiding
   a live preview must never be interpreted as Stop.

**Reviewed proportions.** At 1366 x 768 the default sidebar is 202 px,
the editor column is 620 px and Output is 542 px. Two 1 px dividers
have wider hit regions. The guest has a 4 px inset beside its divider,
leaving 538 px. Build defaults to 164 px. The editor font starts at
15 px. Preserve the user's sizes across layout changes. Keep the
controls compact without changing toolkit-wide theme defaults.

**Divider evidence.** Explorer uses a fixed 190-pixel sidebar. The other
two boundaries already use Ui.split. Dragging at x=243 did not resize
Files. The Build boundary at y=550 showed ns-resize and moved to about
y=440. Dragging the idle Output edge at x=945 had no visible effect.
With Hodgepodge running, dragging from x=946 to 1090 and then from 946
to 790 left the frame at x=946.92 with width 411.06. These probes establish
failed interactions at the apparent edge. They do not establish why or
exclude another active hit area.

**Implement all three boundaries.**

- Sidebar / editor controls sidebar width. Editor / Output divides remaining
  width. Editor / Build controls the log height under code only. Give
  each a continuous visible hairline, a wider draggable area, correct
  resize cursor and hover and focus feedback. Aim for a hit area at least
  8 CSS pixels wide across each divider and a larger touch target.
- Compare with [the split scene](../packages/x2cui/examples/scenes/layout.x).
  Inspect actual split rectangles, nesting, min sizes, draw order and hit
  ownership first. Test idle terminal versus guest and header versus body.
  If the scene fails independently, route the primitive repair to U3.
  Keep iframe placement and overlap fixes in the host.
- Start drag only on the separator. Continue tracking across the editor,
  iframe and beyond the pointer's original target. Retain the release
  even on a fast drag. Restore normal guest input on release, cancellation
  or focus loss. Check that drag does not select text, pan the application
  or leave a stuck cursor. Avoid a permanent overlay over the guest.
- Move only the intended boundary. Keep sidebar width and Build height
  independent of the code/output ratio. Clamp to useful minima, then
  collapse optional panes before controls clip. Preserve the last usable
  size across hide/show, Expand/Restore, file changes and window resize.
  Double-click resets one divider. Provide keyboard adjustment, a visible
  collapse/reopen command and Reset layout. Session memory suffices first.
- Check both directions at the top, middle and bottom of vertical dividers
  and across the horizontal one. Verify pane bounds and guest canvas size
  after drag, pointer release outside, window blur, repeated collapse,
  zoom and return from narrow layout. A cursor change alone is insufficient.

**Mobile development and guest focus.** Keep the side-by-side layout
when both panes fit. Stack them on portrait tablets where practical.
On phones use a file drawer and Code, Output and Build views. Keep Run
reachable in Code, including while the virtual keyboard is open. Keep
source and generated views available in the same editor header. Support
touch selection, paste, indentation, scrolling and external keyboards.
Show Output on graphical success. Return to Code with the first actionable
diagnostic on failure. Preserve focus, selection and app state on rotation.
Check the complete edit, run, inspect, break, fix and rerun loop on hardware.

Reposition the same iframe. Hide it explicitly when its pane is absent.
The IDE hides zero-sized rectangles. A hidden guest must not
cover Code or intercept keys. Return focus to the invoking control when
closing a drawer or menu. Verify both directions with paused and moving
apps in A2. Compare 1366 x 768, 1400 x 900, tablet, 390 x 844 and narrower
widths. Evaluate a touch punctuation row only after keyboard testing.
Defer extra presets and phone simulation until the three dividers work.

### I6. Landing page and Nature examples (inactive)

1. Use cbnPrograms from [example-catalog.ts](../site/src/lib/example-catalog.ts)
   and the existing [manifest](../examples/manifest.txt). Maintain the
   established examples/cbn paths and ordering. Keep the existing path
   and source pairs used by [Ide.astro](https://github.com/gwf/x2c/blob/d7d518d82/site/src/components/Ide.astro)
   and [ide-apps.mjs](https://github.com/gwf/x2c/blob/d7d518d82/site/scripts/ide-apps.mjs) for packaged builds.
2. Enter the editor with the chosen example selected and idle. Preserve
   existing Classic redirects. Reuse filenames, app titles, notes and the
   Nature guide. No separate metadata project. Use I7a's single filter.
3. In empty Output show the example title, a short description and one
   verified suggestion where available. Point to the single Run action.
   On launch replace the introduction with the guest. Do not load or run
   catalog executables on arrival.
4. For Jump to source use an unambiguous excerpt against the current
   document. Offer search if the edit moved or changed. Never apply an
   edit automatically. Start with Hodgepodge.

### I7a. One active file, sidebar toggle, history and filter

- Replace the wrapping tab loop in edit and remove Document.opened and
  its assignments in choose and initialization. Keep the document array,
  selected index and per-document TextField. Use the existing selection
  path for tree, history and example links. A switch changes the active
  document. It never discards a draft. There is no close, reopen, last-file
  state or list of open documents.
- Put the toggle, Back and Forward in a single group. Render it once in
  the visible header. Preserve focus when changing its parent. Give the
  toggle a visible state and accessible Show sidebar or Hide sidebar name.
  Keep the controls fixed when the file tree scrolls. Remember the sidebar
  width, filter and tree position through collapse and restore.
- Begin file history with the initially selected example. Record successful
  visits as document identities plus a current position. Do not copy source,
  workers or simulation state into history. The mockup preloads example
  visits to demonstrate both arrows. A fresh session has neither direction
  available. Disable arrows at either end and show the destination filename
  on hover or keyboard focus when available.
- Selecting a different file appends a visit and drops the forward branch.
  Selecting the current file does nothing. Back and Forward move through
  actual visits, independent of tree ordering. They do not append visits.
  Preserve browser navigation. Do not add visits for filtering, toggling,
  edits, builds, code jumps, resizing or pane changes.
- Save each document's caret and scroll position on departure and restore
  them on return. Keep undo history with its document where supported.
  Update filename, modified marker, cursor position and tree selection
  together. Apply D10 once per actual switch. Ignore late results associated
  with a prior document. History must also work with the sidebar hidden.
- Filter as the visitor types. Match filenames without case sensitivity,
  adding titles and descriptions when available. Include matching files
  inside folded groups. Preserve the underlying group state. Enter selects
  the first match. Escape clears the query. With no matches, show a short
  empty result and keep the current document. History navigation clears a
  conflicting query and reveals the destination group without forcing
  the sidebar open. Keep Find in source independent of Filter.

**Acceptance examples**

1. Start at hp.x, visit mandel.x, then lorenz.x. Collapse the sidebar.
   Back selects mandel.x, Back selects hp.x and Forward returns to mandel.x.
   Both code and Build use the recovered width. The app width is unchanged.
2. Select boids.x from that position. Forward is disabled. Selecting boids.x
   again leaves history unchanged. Back returns to mandel.x with its draft,
   caret and scroll intact. Visit 13 files without losing editor height.
3. Filter for JULIA, select with Enter, and navigate Back to a hidden match.
   Check an empty result, Escape, folded groups, keyboard focus, sidebar
   width restoration and disabled arrows. Filtering alone leaves a paused
   guest and pending terminal input untouched.
4. Exercise D10 during translation, guest initialization and terminal input.
   Verify shutdown, absence of an Install target and no automatic restart
   on return. No stale event may overwrite the selected document's result.
5. Contrast D1 with D10. Pause Hodgepodge, edit it, start a replacement
   and cancel before READY. Check the same generation, palette and
   installation target. Switch away and back. The draft must return
   without the paused program. Verify that reload makes no save claim.

### I7. Editing commands and preferences

- Wire Run through one action for click and primary+Enter. Accept Control
  on macOS if compatible with U1. Keep ordinary Enter in terminal input
  and shortcuts in the focused guest. Expose keyboard help and platform
  labels. Check browser-reserved shortcuts and provide visible alternatives.
- Use the existing find, select and goto operations for an in-editor search
  row with selection prefill, count, previous/next, case, whole word and
  Escape to restore editing focus. Add a collapsible replacement row with
  one undoable change per command. Test no match, wrap, replacement that
  contains the search term and a replacement beyond capacity.
- Expose primary+F, platform Replace, Control+G, Undo/Redo, Tab/Shift+Tab,
  and toggle comment where supported.
  Preserve browser behavior outside the active IDE. Use U2 for missing
  mechanics. Keep the command choices and visible help in the IDE.
- Offer font scale, wrap and reset layout first. Then evaluate line numbers,
  tab width, guides and light/dark/system themes. Keep settings in memory for the prototype. Avoid a preference that the widget cannot honor.
- The editor currently selects the C highlighter. Check x2c methods, lists,
  symbols, templates, interpolation, macros and keywords against actual
  examples. Share any reusable language mode through U2. Avoid an IDE-only
  grammar. Offer a symbol outline only if existing compiler results can
  provide accurate locations without compiling on each edit.

### I8. Installation, player and recovery (reached staging)

The install session owns the transfer experience, including
[ide-host.mjs](https://github.com/gwf/x2c/blob/d7d518d82/site/scripts/ide-host.mjs), the [setup page](https://github.com/gwf/x2c/blob/d7d518d82/examples/ide/app/index.html)
and [player](https://github.com/gwf/x2c/blob/d7d518d82/examples/ide/app/player.js). The app session owns the program
inside the frame. Keep the player independent of the IDE after launch.

Keep the prominent Install action. Apply D7 to the existing handoff.

Show the running name and any failed or differing draft in Install on
iPhone. Use the [current iPhone flow](try-install.md#current-iphone-flow).
Offer Copy link in the installed IDE and Open app in Safari. Disclose the
source in named apps and the edits in modified examples. Preserve the
exact digest, sandbox and offline cache. Keep file transfer internal.

### I9. Original programs (out of scope)

No implementation in this proof of concept. See D9a.

### I10. Inspect the generated C and header (D9b)

- In the source heading, use the filename area for a compact selector
  such as hp.x, hp.c and hp.h. Keep Run beside it. These views share one
  selected example and add no file visits. Keep the Build heading and
  navigation controls in place. On narrow screens use a compact picker.
- Default to editable x2c. Until the first successful translation, indicate
  that Run produces the other views. Selecting a view must not trigger
  compilation. Run always uses the editable source.
- Reuse name, c and h already returned by the translator before the adapter
  sends them to the C compiler. Retain only the current example's latest
  translation. Expose generated text read-only on demand. Measure size and
  mobile memory. Avoid copying into the fixed editable source buffer.
- Show the corresponding generated files even if subsequent C compilation
  fails. Label previous output if the draft changes. Preserve the source
  caret, scroll, undo and running frame. Allow find and copy. A generated
  C diagnostic can open the matching view at its reported line.
- Verify switching between all three views, a failed edit, cancellation,
  executable reuse, switching examples and rotation. Never associate
  generated text or a diagnostic with the wrong submission.

## A. Applications and common app capabilities

The pinned app review session and IDE session agreed on this division.
These are handoffs for the app owner. They do not authorize the IDE
implementer to edit guest chrome or decide a shared app design.

### A1. App-specific content

Supply a readable title, one-sentence description, symbol and unique
source excerpt, proposed edit and observed effect. Verify each experiment
against the shipped source. Keep controls and instructions usable standalone.
Preserve source credits and [the example guide](../examples/cbn/README.md).

| Program | First experiment to verify | Guest behavior to retain during host layout changes |
| --- | --- | --- |
| Hodgepodge | ILL 99 to 9 changed the pattern in the staging review | Pause, generation and selected palette |
| Mandelbrot | Choose an actual iteration or color calculation | Zoom and Back history |
| Lorenz | Choose a system parameter with a clear trajectory change | Orientation and projection |
| Boids | Adjust a steering weight | Settings and moving flock |
| L-systems | Change a production rule | Selected preset and edited rules |

Start with Hodgepodge, then the other four. Use verified content as
available across the 39 Nature examples. I6 owns rendering and navigation.

### A2. Common guest behavior

The app owner designs consistent action labels, icon meanings, tooltips,
popover behavior, legends, touch targets, gestures and keyboard access.
Compose existing x2cui controls first. Escalate a reproduced primitive
failure to U1-U3 with a minimal scene. Do not introduce a new simulation
framework or second host toolbar. The app plan (plans/try-apps.md) owns
portable embedding, transport and packaging choices. The same guest
control must work on third-party pages and self-hosted copies. The page
host expands its existing component independently of the IDE. Verify the
return path and retained state in each embedding. Reset changes app state.
Restore original changes source. Preserve this distinction in help.

Fit controls to the actual guest rectangle, including about 410-424 pixels
on desktop splits, 390 pixels on phones and narrower panes. Check moving
and paused cases across Expand, Restore, dragging and rotation. The app
reviewer observed a paused Hodgepodge at generation 222 retaining its
violet palette on Expand. Verify the return direction as well. Check that
the host keeps the same frame before diagnosing a guest state loss.

### A3. Installed appearance

Keep existing player naming and icons. The app session owns guest controls
and standalone help. Under I8 the IDE owns the button, draft and failure
state, running target and dispatch of host-app. Its detail is the running
program. The event carries draft and failure status separately. The
install session owns the dialog, transfer, setup, player and wrapper UX.

## C1. Independent compiler investigation

Reduce the hp.x case with the same translator and compare native processing
under comparable options. Record the smallest input, actual error and
first failing operation. Consult the language reference before deciding
the intended diagnostic. Correct the responsible compiler or adapter only
after reproduction. Keep a focused regression for the reproduced abort.
Do not special-case the word oops in the IDE or infer the cause from Map.

## Verification and deferrals

Use the existing [IDE browser exercise](https://github.com/gwf/x2c/blob/d7d518d82/site/tests/ide-browser.mjs),
[installation exercise](https://github.com/gwf/x2c/blob/d7d518d82/site/tests/ide-host-browser.mjs) and
[Classic exercise](https://github.com/gwf/x2c/blob/d7d518d82/site/tests/try-browser.mjs) as appropriate on a
local build described in [the IDE README](https://github.com/gwf/x2c/blob/d7d518d82/examples/ide/README.md).
Adapt coordinate-dependent interactions when controls move. Preserve
worker reuse, console reads, cancellation, output identity and manifest
expectations. Keep optional checks optional. No new recurring gate.

Walk through the Hodgepodge scenario on desktop, phone and tablet.
Record first useful frame, first build, changed build and unchanged rerun
separately. Compare visible lines and transfer bytes under matched conditions.
Report untested devices and transfer modes. Preserve optional checks.
Defer automatic rebuild, accounts, cloud sync, project management, debugger,
language server, collaboration, AI and extensions.

## Plan review

- The catalog supplies source pairs. The translator supplies generated
  text. The adapter establishes launch and the live frame supplies the
  installable program. Reuse those facts. No second compiler parser,
  executable validator, simulation state mirror or guest lifecycle protocol.
- Remove the rail, repeated toolbar layers and nested outlines. Replace
  sticky change flags and duplicated title choices. Delete the wrapping
  tab loop and opened flags. Reuse selected and existing document storage.
  A session history of identities and a cursor is necessary to retrace visits
  and branch after Back. Keep filtering independent of document ownership.
  Reuse Ui.split before changing shared controls.
  Reuse editor selection, search, focus, worker reuse and existing transfer
  checks. Retain source identity for attempts and displayed output. Reuse
  translator results for read-only inspection. Bound retention to the
  selected example. No persistent draft store or second catalog.
- Use ordinary x2c document fields, Ui operations and direct event handling.
  Workers, frames and the clipboard remain with platform
  owners. Review the authored diff for deletion and reuse before publication.
- Negative cases protect against the compiler abort, stale diagnostic jumps,
  source overflow, unintended execution during preparation, ambiguous experiment selection,
  stale history targets, late events after switching, stuck divider drags, duplicate key insertion,
  installation of the wrong version and unusable links or files.
  Reuse existing mismatch and link validation. Explain
  failures at their owning boundary. No proposed new language validator,
  invented source mapping or dedicated compiler diagnostic before reduction.
