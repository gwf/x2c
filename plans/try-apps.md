# Common controls and experiments for /try applications

> Status: Section 2 is integrated on dev. 242a4ed8d and 61bcd9216 piloted
> the controls and Expand app / Restore size in Hodgepodge with
> `examples/ide/expand.mjs`. 678c39f72 moved the toolbar, rate slider,
> Parameters, Help and palette strip into `examples/cbn/chrome.x` for all
> 39 programs and reserved embedded sizing for every graphical example.
> 677cbc30d documented them. Section 3 was still a
> proposal when the IDE left this repository. No catalog experiment
> records exist, and Orders still shows Newest first and View
> all. Section 1 lists optional toolkit probes. Whether any ran is not
> recorded. The listed verification has no recorded result.
> Scope: 39 Beauty of Nature programs and four Graphics examples at
> 7432b4b44. Companion to plans/try-ide.md. Decisions below apply before
> the affected work.
> The IDE left this repository for the separate x2c.build project on
> 2026-12-22. See [x2c-build.md](x2c-build.md). Its paths and `/try/` below are
> historical, and links to its files name the last commit that held them.

## Outcome and ownership

A visitor can slow an ongoing experiment, inspect a single change, try
another palette and return to an earlier one without losing the experiment.
Changing apps should preserve the meaning and location of familiar actions.
Keep each example readable, editable and runnable on its own.

The staging review opened all 43 programs and compared the delivered sources
with this checkout. Interaction coverage was selective. The six HP, Mandel
and Lorenz mockups illustrate proposals. They do not establish native
behavior, final layout, model defaults or performance. In particular the
mock HP starts paused at 15 generations/s. The shipped HP starts running
with a target of 60. Preserve the latter initially.

| Owner | Deliverable and boundary |
| --- | --- |
| IDE session, I1-I8 | One host command row, title, file selection and closing, resizable panes, build state, Run, Stop, Restore original, Install and IDE layout transitions. Own source selection, metadata delivery, player, setup, installed launch and recovery. |
| x2cui, coordinated through IDE U1-U3 | Reusable component behavior and platform input. Send one reproducer per shared defect to that owner. No parallel package patch. |
| This plan, IDE A1-A3 | App controls including Expand/Restore, portable embed behavior, help, timing, data, drawing, experiments, short display names and proposed installed icons. No dependency on an IDE being present. |

Gary's embedding requirement supersedes the earlier I5 placement of
Expand/Split. Keep Install and IDE commands in the host row. Remove the
mock output title row. Start directly with the guest toolbar. Put one
Expand/Restore control in the app chrome. The containing layout owns
the actual size and reports the result. The host may terminate
the app on Stop or file switch. Layout changes alone preserve the running
instance. The IDE owner resolves D10 on document switching.

## Decisions for Gary

| ID | Recommendation | Consequences and alternative |
| --- | --- | --- |
| A | Keep the examples independent. Start with ordinary x2cui calls. For nontrivial repeated palette math, decide where reusable code belongs after measuring the three pilots. | Copying a full generator into each editable program obscures the examples. An imported helper requires native availability, browser SDK packaging and support for installed and exported builds. A public x2cui feature increases its API and support surface. Prefer a small existing import if suitable. Do not introduce a module, new compiler input or generator without agreement. |
| B | Preserve current initial rates and autoplay. Give each endless simulation a visible slider down to one logical step/s. Use target steps/s even for batched programs. | Replacing Steps/frame changes a control and the highest reachable rates. Preserve equivalent throughput options or retain an advanced batch setting until tested. Decide whether the first visit should instead start slower. |
| C | Keep existing initial colors. Generate an open-ended sequence with reversible navigation for scalar artwork. Keep semantic categories stable. | Recommend deterministic generation by random session seed and position, with no growing history. Decide whether exact mset output, saving a palette between launches, or additional brightness/saturation controls are wanted. Those require more code or storage and are outside the first pass. |
| D | Use IDE D5 and D7 for canonical names, content location, link identity and installed names. Supply one source experiment per app. | The manifest note is useful prose but has no title or anchor field. Avoid a second catalog. Do not change the six-column format, link protocol or install payload independently. |
| E | Approve individual extensions by group after the common controls. Keep comparisons inside one app initially. | Linked apps, simultaneous simulations, persistent history, additional models and general editing tools increase code, memory or UI complexity. Cross-file state transfer conflicts with stop-on-switch. Keep original equations, seeds, objectives and credits unless separately agreed. |
| F | Keep Counter minimal. Make Orders and Mail honest local demos first. | Decide whether to build working pagination, folders and local composition, or remove unsupported actions. No real mail, network or persistence implied. |
| G | Ship a portable page component with each app. Recommend a small host-side wrapper for both same-origin copies and cross-origin frames. | Decide whether plain iframe markup without any parent script must also enlarge beyond its box, whether expansion fills the page viewport or a designated region, and where the reusable adapter ships. A frame cannot independently resize an unrelated parent page. Browser fullscreen is a separate, permission-dependent fallback. |

## 1. x2cui work

No confirmed toolkit change is a prerequisite. Start in the examples.
Use the [book](../docs/src/guide/x2cui.md), the pinned package in
[packages/x2cui](../packages/x2cui/README.md) and these working examples.

| Probe | Reuse first | Evidence that would warrant a toolkit change |
| --- | --- | --- |
| Compact actions and overflow | `examples/scenes/chrome.x` under the package, toolbar buttons, separators, spacer, or an ordinary row with icon buttons | A correctly sized control clips, loses selection or cannot take focus in an isolated scene. A badly allocated guest row belongs in section 2. |
| Speed and exact input | `examples/gallery/selection.x`, `Ui.slider`, `Ui.number`, focused key handling | Pointer release outside, keyboard increments or touch dragging fail with the same bounds outside the app. |
| Parameters, help and dismissal | `examples/gallery/overlays.x`, `smart_inputs.x`, popover toggle and existing placement options | A minimal anchored popover escapes the viewport, passes a press through to the canvas or loses focus on dismissal. |
| Palette strip and canvas | Existing buttons, custom drawing, gradient or small image, canvas hit results and image viewer | A standalone scene cannot draw or activate the required selection using supported operations. Reproduce before requesting a new primitive. |

For a failure, isolate native versus Wasm, focused guest versus embedded
host, and x2c binding versus pinned CUI. Include the input sequence,
actual bounds and expected result. Check existing component tests in
`packages/x2cui/tests/` and reuse the nearest scene. Refer global event
routing, keyboard capture, tooltip or accessibility issues to U1/U3.
Review public contracts, caller costs, upstream ownership and any pinned
patch with D6 first. Update the book if approved behavior changes.
Keep model clocks, random color generation, example metadata and host
commands outside the toolkit by default.

## 2. Common application chrome

### Geometry and controls

Use one quiet row above the view. Aim for 36-40 logical pixels on desktop,
18-20 pixel outline glyphs, and 44 pixel touch targets. Use one accent
for selection, a visible focus ring and disabled states. Reserve filled
buttons for the primary action. Tooltips and accessible names describe
the action. Show labels where they carry information, such as 3D or Fern.

| Guest | Left to right | Slim footer |
| --- | --- | --- |
| HP | Play/Pause, Step, Restart, speed slider with gen/s, flexible space, Parameters, Help | Generation, previous/gradient/next, playback state if space |
| Mandel | Back, Home, minus, magnification, plus, Places, flexible space, Parameters, Help | Iterations, palette strip, zoom gesture or coordinates |
| Lorenz | Projection, Home, minus, magnification, plus, flexible space, Parameters, Help | Parameter b, palette strip, rotation hint |

Use triangle/pause bars, triangle against a bar for Step, circular arrow
for Restart, house for Reset view, chevrons for history, pin for Places,
sliders for Parameters and circled question mark for Help. Keep camera
history separate from color history. Omit irrelevant groups. Conventional
Graphics examples use ordinary task actions, without a simulation bar.

- Lay out from the actual guest rectangle. Derive drawing and hit bounds
  from remaining space after controls. Replace fixed deductions such as
  HP's `height - 52` where they represent toolbar geometry. Keep world
  dimensions separate from display size. Preserve aspect and pointer
  mapping on resize. Avoid a second image-viewer toolbar on opening settings.
- At 410-424 and 390 px remove redundant text first. At 320 px, three
  44 px transport targets plus 132 px for slider/value and one 44 px
  overflow target leave 12 px for gaps. Put Parameters and Help in that
  overflow if needed. Below this, move Restart, then Step into overflow.
  Keep Play and rate reachable. Drop the footer hint first. Retain a
  tappable color preview and previous action. Coordinate an actual
  minimum with I5 if even those cannot fit. Do not silently clip.
- Open a single anchored inspector over the view. Use a compact sheet
  when it would otherwise cover the controls. Escape, outside tap and
  the invoking button dismiss without a canvas action. Return focus.
  Keep selected values. Do not resize or recreate the world on dismissal.
- Pair frequently explored values with precise input. Apply cheap changes
  live. Commit expensive recomputation on release or Apply. Mark options
  that restart a world before committing them. Show units and defaults.
  Keep controls usable by keyboard and touch. Respect focused text input,
  slider arrows and host shortcuts. Avoid global key handlers.
- Step pauses and advances one model unit. Next point moves a cursor.
  Restart repeats current conditions. Home restores the view. Restore
  defaults resets parameters explicitly. Preserve separate preset reload
  and interpreter reset meanings. Keep source restore exclusively in I3.
- Show a compact status line with stable-width values and units.
  Help explains the model, meaningful colors, first gesture and one
  experiment. A legend must remain understandable without hue alone.
  The IDE provides source navigation. Standalone help names the function.

### Expand every app as a page component

This applies to all 43 apps, including Counter, Orders, Mail and To do.
The user clicks the same bottom-right outward-corners button wherever
the app is embedded. Show inward corners while expanded. Name the action
Expand app or Restore size. Reserve its hit area after the palette strip.
For a simple app without a footer use the same corner without adding a
simulation bar. Never cover content, form controls or scroll handles.

| Context | Expansion and restoration |
| --- | --- |
| Playground | Use the existing workspace expansion and return to the prior split, including divider positions and pane visibility. Keep IDE commands accessible. |
| Third-party article using a remotely served app | The page component enlarges its own live frame to the page viewport. Leave browser controls available. Restore the original place in the article. |
| Third-party site serving its own copy | Use the same component and relative assets under the site's chosen path, including a subdirectory. No connection to staging, the IDE, the compiler or the original publisher at runtime. |
| Standalone window or installed app with no larger container | Omit the control if there is nowhere to expand. Do not confuse installation, opening a tab or OS fullscreen with page expansion. |

1. Coordinate with I8 on a relocatable runnable build and its required
   player, Wasm, fonts and support assets. Document a short embed example
   and a copy-and-serve example. Derive resource URLs from the installed
   asset location. Check framing policy, content types and required
   browser features. Do not assume that an install link is an embed URL.
2. Reuse the current instance. In the IDE, inspect `result_pane` and
   `draw` in `examples/ide.x` and `place` in `examples/ide/compiler.mjs`.
   Keep I5 responsible for sizing. On a website keep the same element
   mounted. Expand its wrapper in place, preserve the inline footprint,
   account for ancestor clipping and stacking, and restore normal flow
   using the current responsive width. Do not reload, move the iframe
   to another document, rebuild, or serialize the simulation.
3. Keep the contract limited to availability, requested size mode and
   actual size mode. Prefer an existing local callback when possible.
   Where the button is inside a cross-origin guest, the embedding page
   must cooperate. If using window messages, bind each request to the
   expected frame and origin, target the intended origin and ignore
   unrelated or replaced frames. Exchange no source, model or install
   data. Update the button only on actual transition. Review G before
   adding any public guest API or transport.
4. Restore with the same button or Escape after dismissing any open
   popover. Return focus and page scroll to the app. Keep a visible exit
   on touch devices. Restore any temporary scroll and focus restrictions
   on dismissal or removal. Expanding one of two embeds must leave the
   other running at its original size. Handle resize and rotation while
   expanded. Keep the containing page usable if expansion is unavailable.
5. Test ordinary page expansion without fullscreen permission. For a bare
   cross-origin iframe without the host adapter, document the limitation
   and only offer browser fullscreen if separately approved and available.
   Never show a successful transition after a denied request. See
   [window messaging](https://developer.mozilla.org/en-US/docs/Web/API/Window/postMessage)
   and [fullscreen requirements](https://developer.mozilla.org/en-US/docs/Web/API/Element/requestFullscreen).

### Playback

Keep the app's frame loop, existing step function, time source and wakeup
operations. A slider must slow actual computation. Reducing redraw alone
would hide intermediate states. Change the target without reseeding,
altering the integration interval, skipping generations or resuming a
paused run. Use a continuous control with discrete logical rates. Give
the slow end more travel for large ranges.

| Endless programs | Current nominal cadence to preserve at default |
| --- | --- |
| hp, boids, life, gsw, sipd | 60, 60, 15, 20, 8 model advances/s respectively |
| eipd, gaipd, gabump, gasurf, gatask | 5, 5, 7, 7, 7 population advances/s respectively |
| vants, termites | 60 batches/s of 100 world steps by default. Existing range 1-500 per batch. |
| mlp | 24 batches/s of 128 training updates. Step already performs one update. |

For single advances, schedule the next deadline and request a wakeup.
For batched models compute the number due from elapsed time, carrying the
fraction. Bound work by the existing batch limits. At slow rates run one
unit per deadline. Reset elapsed debt after a stall, pause or background
interval. Never replay elapsed background time on resume. Prefer slow
progress to a blocked UI. Label requested rates as targets where needed.
Do not use a second timer thread. Preserve the model's measurement points
when batching, especially MLP error calculation.

Keep the stop conditions of ca, diffuse, ifs, assoc, hopfield, zcs and
zcscup. Preserve gastring's first-match pause and explicit continuation.
Use the same rate control if continuous replay needs slowing, including
gastring after continuation. Never restart a completed run by changing
speed. Keep static plots, bounded evaluations and cursor controls free
of unrelated playback controls.

### Palette exploration

Follow mset's previous, ramp and next interaction. Its footer retains
seeded entries and its generator uses hue families and OKLab distances.
The mockup approximates that design. Exact color parity is undecided.

1. Keep the original rendering at position zero. Retain previously
   available alternate schemes as reachable choices in the sequence.
   Disable Previous at zero. Pressing the ramp or Next advances once.
   Previous then Next must restore identical stops. No picker list.
2. Choose a session seed independently of model randomness. Derive each
   subsequent palette from that seed and the position. Generate a few
   coordinated hues, vary lightness intentionally, reduce chroma to fit
   sRGB and reject visually indistinct adjacent stops during generation.
   Keep the preview and renderer on the same stops. Avoid retaining a
   growing list or allocating during normal redraw.
3. HP maps cell states through a small table. Preserve the endpoints and
   legibility of the recovery boundary. Mandel, Julia and Spider recolor
   existing escape counts, including partially completed frames. Keep
   interior pixels distinct. Lorenz maps the existing trajectory color
   coordinate without integrating again. Preserve each plot's meaning.
4. Extend to Life, Diffuse, IFS and compatible scalar views. Keep Boids
   heading cyclic. Preserve named strategy colors, species, targets and
   categorical legends unless the colors and legend change together.
   Do not relabel numeric magnitudes by changing the underlying data.
5. Check rapid cycling while moving and paused. Identical model runs with
   and without palette input must agree at the same step. Returning to a
   palette at an unchanged view must restore its rendering. Measure
   recolor latency separately from model computation on the same device.

## 3. Individual applications and source experiments

Each row identifies a first useful improvement and a candidate edit.
The final column states what to compare, not a claim of observed output.
Implement the first six as pilots before extending by subject. Preserve
the existing programs and filenames in [the guide](../examples/cbn/README.md).
The four Graphics sources live in `packages/x2cui/examples/`.

For IDE A1, author a readable title, one sentence, owning symbol, unique
source excerpt, exact replacement, reproduction steps and observed effect.
Run unchanged and edited shipped source in the playground at the same
seed, view and logical step. Restore and repeat. Prefer a clear visual
effect on a phone. Replace ambiguous or uninteresting edits. Hand only
verified records to I6. Recheck after source edits. If a draft no longer
matches uniquely, I6 should avoid jumping to a guessed line. Preserve
credits and provide short title, icon candidate and standalone help to I8.

### First six

| App | Guest work and acceptance | Source selection and comparison |
| --- | --- | --- |
| Hodgepodge (hp) | Show generation outside Settings, health legend and growth control. Step through recovery. Later allow painting infection and inspecting a neighborhood. | Enum `ILL = 99` to `ILL = 9`. IDE reviewer saw a changed pattern on phone-size Chrome. Repeat at a fixed generation and explain saturation with Growth 34. |
| Counter (counter) | Keep the smallest installable example. Make the current count legible and keyboard activation obvious. Preserve count on resize. | In main change `clicks++` to `clicks += 2` and align Add one with Add two. Select the entire small button block. Check three activations yield six. |
| Mandelbrot (mandel) | Keep box zoom, Back and Spiral. Add Home, magnification, coordinates and named Places. Later add overview rectangle and forward history. | In escape change `b = 2 * a * b + y;` to use -2. Compare the full-set outline before zooming. |
| Lorenz (lorenz) | Keep drag rotation and projections. Expose b and label Delay. Later add moving marker, trail and nearby starting point comparison. | In main change `Lorenz flow = {5, 15, 1, 0.02}` to use 28 for b. Compare the same camera and time interval. |
| Boids (boids) | Select a bird and display neighbors and steering contributions. Name centering, alignment, avoidance and clear view. Preserve trails and count. | In main set the second weight in `Weights weights = {0.4, 0.2, 1, 0.8}` to zero. Compare alignment at a fixed step. |
| L-systems (lsys) | Show preset and depth. Retain last valid drawing during editing. Explain turtle symbols. Later animate successive depths. | In presets remove the last F from the Weed production only. Compare branching at depth four. |

### Fractals and flows

| App | Guest work and acceptance | Candidate edit and comparison |
| --- | --- | --- |
| Julia (julia) | Name each constant, display its value and separate preset changes from Back. Later add a local parameter map. | Replace the first constant (0.3, 0.6) with (0, 0). Compare the boundary. |
| Spider (spider) | Surface Memory and explain the changing constant. | Change image.memory from 0.5 to 0. Compare the same region. |
| Iterated maps (ifs) | Show point count and optionally isolate transformations with weights. | Reduce SAMPLES from 800000 to 8000. Compare final coverage. |
| Multiple reduction copier (mrcm) | Label depth and orientation mark. Show parent copies across depths. | Start depth at 1 instead of 3. Count the first copies. |
| Diffusion (diffuse) | Surface walker visibility, deposits and attachment close-up. | Start with one walker instead of 20. Watch individual attachments. |
| Rossler (rossler) | Label axes and direction. Later sample crossings of a selected plane. | Change c from 5.7 to 4. Compare successive turns. |
| Predator and prey (predprey) | Identify three state variables and link a time cursor to their traces. | Change Ecology alpha from 1.5 to 1.3 and compare the orbit. |
| Mackey-Glass (mg) | Distinguish feedback lag from reconstruction lag. Mark the three source samples. | Change the final Feedback value from 6 to 2. Compare projections of the same signal. |
| Fish and sharks (lotka) | Label curves and time. Synchronize a phase plot with the existing scrubber. | Change first Rates coefficient from 1.5 to 1. Compare peak spacing. |

### Maps and control

| App | Guest work and acceptance | Candidate edit and comparison |
| --- | --- | --- |
| Orbit (gen1d) | Show recurrence and selected sample. Use Next point. Compare nearby starts. | Change the home start from 0.123456 to 0.5. Inspect the first three logistic samples. |
| Cobweb (phase1d) | Identify diagonal and function. Reveal a construction step and its input/output. | Start with 3 instead of 10 points. Compare the revealed path. |
| Bifurcations (bifur1d) | Show rate interval, movable slice and orbit inset. Replace Aux in all three apps with frequency factor or Gaussian concentration as appropriate. | Change the Detail lower bound from 0.84 to 0.95 and select Detail. Compare the visible interval. |
| Henon attractor (henon) | Label delayed coordinates, Swap axes and density. Show successive points. | Set home delay from 1 to 2. Compare the two shapes. |
| Henon warp (henwarp) | Show original square and preceding outline. Offer previous step by replay from the seed if cheap. | Reduce lattice edge from 301 to 31. Inspect gaps after folding. |
| Henon bifurcations (henbif) | Name the swept axis, show the fixed value and a local attractor preview. | Invert the initial sweep flag. Confirm the axis and fixed parameter both change. |
| Henon control (hencon) | Label shaded intervals, orbit and force. Compare against control off. | Move first activation from 50 to 80. Inspect the delay in intervention. |

### Cellular systems, ecology and strategy

| App | Guest work and acceptance | Candidate edit and comparison |
| --- | --- | --- |
| Totalistic automata (ca) | Map each neighborhood sum to an editable next state. Keep digits, Lambda and existing rule errors. | Change initial rule 0110 to 0100. Compare the first rows from the same seed. |
| Life (life) | Show population and generation. Allow paused drawing, erasing and pattern stamps. Distinguish editing from panning. | In World.step also allow birth for a dead cell with six neighbors. Find a preset and generation with an actual difference. |
| Virtual ants (vants) | Decode turns as arrows paired with cell states. Follow one ant and indicate heading. | Reverse the initial 10 rule to 01. Trace the first turns. |
| Termites (termites) | Distinguish carrying from searching and show pickup/drop close-ups. Measure pile distribution only on request. | Change density from 0.3 to 0.1 and compare pile formation at equal steps. |
| Grass, sheep and wolves (gsw) | Keep species key visible. Synchronize census and grid. Mark rescue and extinction events. | Reduce initial wolves from 50 to 10 and inspect population history with the same rescue setting. |
| Spatial dilemma (sipd) | Inspect neighbors, strategy and last scores. Later paint a strategy patch. | Change starting noise from 0 to 0.1. Compare territory boundaries. |
| Strategy ecology (eipd) | Explain strategies and payoff matrix. Highlight a share history and extinction. | Change the first payoff from 3 to 4 in Population.step. Compare shares at the same round. |
| Evolving strategies (gaipd) | Decode the best genome into conditional replies and show a sample match. Explain the current payoff of 4 for mutual cooperation. | Change initial memory from 1 to 2. Inspect the number of reply columns. |

### Search, learning and interpretation

For genetic searches distinguish current best from best ever. Plot mean
and best over a bounded visible interval if useful. Keep recorded data
out of the fitness and selection calculations.

| App | Guest work and acceptance | Candidate edit and comparison |
| --- | --- | --- |
| Evolving text (gastring) | Expose the target, exact matches and consensus as different measures. Later inspect two parents and mutations. | Replace the initial target with "hello". Compare column count and first exact match. |
| Gaussian search (gabump) | Drag peak position and width. Mark population, current best and optimum. | Change variance from 0.05 to 1. Compare peak width. |
| Nine peaks (gasurf) | Mark local and global peaks. Show population spread and recent path. | Lower the central coefficient from 1.5 to 0.5. Recheck which peaks are highest. |
| Task assignment (gatask) | Label workers and tasks. Show contributions and maximum-score gap for valid permutations. | Change first matrix entry from 10 to 1. Re-evaluate the best assignment. |
| Hopfield assignment (hopfield) | Separate activation from chosen cells. Mark row/column conflicts. Report cost gap only for valid assignments. | Increase gain from 0.5 to 1. Compare conflicts at equal updates. |
| Associative memory (assoc) | Compare stored letter, editable cue and recall. Show errors and mistaken recall. | Raise noise from 0.16 to 0.4. Compare damaged pixels and final errors. |
| Perceptron (mlp) | Show RMS history, XOR truth table, paired predictions for continuous data and reconstruction for compression. | Increase hidden units from 2 to 4. Compare XOR predictions at equal update counts. |
| ZCS Woods (zcs) | Link sensed neighbors, matching rule, chosen move and reward. Keep the board visible during inspection where possible. | Reduce TRIALS from 5000 to 50. Compare the stop point and last-50 history. |
| ZCS Cups (zcscup) | Show memory transitions and the rule that changed the bit. Trace collection order. | In the action update keep memory at zero. Compare trial lengths without assuming failure. |
| Stutter (stutter) | Use Evaluate for Lisp. Pair forms and results, mark intentional errors and explain persistent bindings. Separate clearing results from resetting bindings. | In the Lists definition of twice apply f a third time. Compare the list returned by repeated cdr. |

For the supplied 6 by 6 matrix the review enumerated 720 assignments.
The maximum is 44 points and the minimum is 11 cost units. The two programs
have opposite objectives. Do not compare their scores directly. For an
editable matrix, compute the reference once from the actual values if
showing a gap. Otherwise leave the numbers in the original example notes.
Never display those constants as universal optima.

### Other Graphics examples

| App | Guest work and acceptance | Candidate edit and comparison |
| --- | --- | --- |
| Orders (orders) | Fix ascending IDs labeled Newest first. Show six real rows and correct totals. Page 3 previously left rows unchanged. Remove fake pages and View all unless backed by data. Fit customer, amount and status in a compact view. Expose existing filtering and selection. | Change Ravi's price from $1,236.80 to $12.00. Sort numerically and check row position. |
| Mail (mail) | Resolve inert Folders and Compose. Distinguish no search matches from an empty inbox. Expose row actions without right-click and show the selected message. | Change the first sample's unread flag. Inspect its dot and weight before selection. |
| To do (todo) | Preserve Enter, filters and confirmation. Allow title editing and single-delete undo. Make counts and active filter visible. | Change the new task's initial done flag to true. Add one and compare Open and Done. |

## Sequence and verification

1. Record current guest bounds, screenshots and existing controls. Start
   A1 with HP and Counter. Check title/anchor delivery with I6 before
   authoring catalog records in bulk. No dependency on final metadata
   storage for standalone interaction design.
2. Try the common layout in HP, Mandel and Lorenz. Check narrow and
   expanded forms before extracting anything. Include a cross-origin article and a locally served copy in the pilots.
   Assess A-C and G against actual
   source size, package dependencies and runtime costs. Isolate toolkit
   failures per section 1. Keep IDE fixes with the IDE owner.
3. Check the layout against Boids and L-systems, including live weights
   and multiline rule editing. Resolve F independently. Roll out common
   controls by behavior, then pursue approved domain extensions from
   section 3. Recheck source experiments on the final forms.
4. Update the example guide and control descriptions. Coordinate any
   changed host coordinates with the owner of `site/tests/ide-browser.mjs`
   and `site/tests/ide-host-browser.mjs`. Review the catalog assembled by
   `site/src/lib/example-catalog.ts` and `site/src/components/Ide.astro`.
   Preserve independent source builds and existing Classic links.

Use focused checks during implementation, without new recurring gates.

- Compare native and browser guest controls at desktop, 424, 390, 320
  and the smallest supported split. Include a short landscape viewport,
  keyboard-only navigation, touch, dismissal, large text and pointer
  release outside. Distinguish emulation from physical phone evidence.
- Exercise Split to Expand and back, host divider drags and rotation.
  Check paused and moving cases. The reviewer observed paused HP retain
  generation 222 and violet on Expand only. Verify the same guest instance
  first. Check HP seed, speed, palette and next step, Mandel Back history,
  Lorenz orientation, Boids flock, L-system edits and Counter count.
  Check whether any resize currently reseeds or clears accumulated points.
- Compare 10 seconds at 1 step/s with the original target on the same
  device. Record update counts, elapsed time and responsiveness separately.
  Pause, wait, change rate, Step and resume. Expect exactly one update
  while stepping and no catch-up burst. Check batched models and end states.
- Verify each palette on actual model data. Check endpoints, adjacent
  contrast, previous/next fidelity and unchanged model state. Compare
  redraw cost with baseline at equal dimensions and rate. Review code
  growth, build time and Wasm size before widening any shared dependency.
- For every app check inline, expanded and restored in both a remote
  embed and a copy hosted below a different path. Include a phone-width
  article, a scrolled page, two simultaneous frames and a site without
  fullscreen permission. For the copy, block the publisher origin and
  verify launch, controls and restore. Compare state before and after,
  including cursor, selection, scroll, text drafts and running state.
- Run each approved experiment from its catalog entry and standalone.
  Check installation handoff on representative apps with I8. Record
  unsupported devices and skipped comparisons explicitly.

## Plan review

- The host supplies the guest rectangle, source and lifetime. Each model
  already owns its state, stop conditions and valid ranges. Consume those
  facts directly. I6 owns unique source selection. No guest-side recheck.
- Replace wrapping action rows, duplicate zoom controls, two-color
  toggles and frame-based speed labels where superseded. Reuse x2cui
  components, app loops and existing escape counts. A rate deadline or
  fraction preserves slow stepping. A seed and position reproduce colors
  without unbounded storage. No general scheduler, new renderer, model
  registry, second catalog or mandatory palette cache. A page adapter is
  necessary for page layout outside the frame. Keep it independent of
  the model and reuse the existing player.
- Keep typed values, ordinary x2c methods and direct UI calls beside each
  model. Review repeated math after the pilots. Resolve A before adding
  a shared dependency. Keep optional telemetry bounded and local.
- No new model validator or diagnostic. If window messaging is selected,
  check sender, origin and expected size action at the receiving boundary.
  A foreign or stale request must not resize another app or trap page focus.
  Exercise ignored requests in the two-frame check.
  Reuse existing rule and target checks. Investigate failed interactions
  in the owning component. Review the authored diff for deletion, reuse
  and unintended caller costs before publication under existing practice.
