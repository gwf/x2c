# The Computational Beauty of Nature

Copy a model from this directory into a new file at
[x2c.build](https://x2c.build/ide/) and press **Run**. The browser SDK
supplies the shared `chrome.x` file for a model in the workspace root.
Change an equation and run it again, or use the controls to
explore the current build.

- **Parameters** opens the model or view settings. Drag a numeric field
  sideways. With the focus ring visible, use the arrow keys to adjust
  it. Click or press Enter to type. While typing, the value appears
  beside the label and the arrow keys move the caret. Press Enter to
  apply the value. The reset arrow restores the panel defaults.
- On short displays, use the up and down buttons to scroll through
  settings. Hodgepodge uses tabs for its three parameters.
- For continuous simulations, the speed slider sets a target rate.
  **Step** pauses and advances one step. On narrow displays, look under
  **More** for Step or Restart.
- Where a color ramp appears, select it for another palette. Use the
  left and right arrows to revisit colors without restarting the model.
- **Expand app** and **Restore size** resize the live app. The IDE's
  **Restore** command discards source edits.

These ports follow Gary William Flake's
[original C programs and data](https://github.com/gwf/CBofN/tree/126f6ba7b567ced9864a30c59262ba6db7c6f564).
Each port credits the original author and links to its C source. See the
[original comments and notices](https://github.com/gwf/CBofN/tree/126f6ba7b567ced9864a30c59262ba6db7c6f564/src)
and [distribution terms](https://github.com/gwf/CBofN/blob/126f6ba7b567ced9864a30c59262ba6db7c6f564/COPYING).
The five groups below follow the 38 programs in
[Makefile.inc](https://github.com/gwf/CBofN/blob/126f6ba7b567ced9864a30c59262ba6db7c6f564/Makefile.inc).
[Spider](spider.x) is the additional standalone program in the C source
directory. `maps1d.c`, the plot drivers and the utilities support those programs.

## Computation

- [stutter](stutter.x) evaluates a small Lisp with dynamic scope. Try
  adding a third call to `f` in the definition of `twice`. **Evaluate** keeps bindings.
  **Reset** clears the environment and reloads the selected source.
  **Sample** includes two deliberate errors. **Fibonacci** computes 610 in
  unary and converts it to a list of digits. **Fractions** takes a Newton
  step. These three scripts come from `sample.slp`, `demo.slp` and `float.slp`.
  Evaluation runs in slices. The interpreter has 10,240 pair cells, 512
  atoms and 2,048 call and binding slots. It shows the latest 100 results
  with long lists abbreviated.

## Fractals

- [diffuse](diffuse.x) grows a branching cluster. Show the walkers in
  Parameters to see how they reach the branches.
- [lsys](lsys.x) draws twelve presets from the Java applet. Edit the
  axiom and replacement rules under **Parameters**.
- [mrcm](mrcm.x) applies every affine map to a square. The L shows its
  orientation. [ifs](ifs.x) samples one map per point instead. Each offers
  eight sets of coefficients from `ifscma.txt`.
- [mandel](mandel.x), [julia](julia.x) and [spider](spider.x) use the
  same zoom gesture. Tap or drag a box, then select **Back** to return.
  Compare their `escape` functions. Julia fixes the constant while Spider
  updates it on every iteration. Palette changes reuse the escape counts.

## Chaos

- [gen1d](gen1d.x), [phase1d](phase1d.x) and [bifur1d](bifur1d.x) show
  an orbit, a cobweb diagram and a parameter sweep. Compare the logistic,
  tent, sine and Gaussian maps in `Map1D.next`.
- [henon](henon.x) plots the attractor. [henbif](henbif.x) sweeps either
  parameter. [henwarp](henwarp.x) folds a colored square.
  [hencon](hencon.x) shows how small control forces change the orbit.
  Henon and Hencon use fixed starting values from the Mac C runs.
- [lorenz](lorenz.x), [rossler](rossler.x) and [predprey](predprey.x)
  let you rotate the trajectory by dragging. Switch to a plane or a
  time-delay plot. [mg](mg.x) builds three coordinates from a single
  time series. Change its feedback lag and plot lag independently.
- [gsw](gsw.x) simulates grass, sheep and wolves on a grid.
  [lotka](lotka.x) plots fish and shark populations over time. Drag along
  the curves to compare both populations at the same instant.

## Complex systems

- [ca](ca.x) accepts a totalistic rule or generates one for a target
  lambda. Each digit gives the next state for one neighborhood sum.
  Choose 2 to 4 states and a radius of 1 to 3.
- [life](life.x) includes five starting patterns and optional wrapping.
  [hp](hp.x) is the hodgepodge machine. Inspect one generation at a time
  or change the palette as the waves spread. Set the speed from 1 to
  60 generations per second. Step pauses and advances one generation.
  Restart repeats the initial grid with the current rule. Open Parameters
  and lower Growth to 12. Compare the waves with the default of 13.
  On a short display, select one of the three parameters at a time.
  Drag a field sideways, use the arrow keys or click to type a number.
  Press Enter to apply the edit or Escape to cancel. Growth uses whole
  steps and the divisors use tenths. The reset arrow in Parameters
  restores all three defaults.
  In narrow views, look under More for Restart, Help and, when needed, Step.
  Click the color ramp to advance. Use the arrows to revisit colors.
  The ramp runs from healthy to ill. Color changes leave the cells alone.
- [boids](boids.x) steers a flock. [termites](termites.x) collects chips
  into piles. In [vants](vants.x), change the sequence of turns.
- [sipd](sipd.x) plays the prisoner's dilemma between neighbors.
  [eipd](eipd.x) plots how the proportion of each strategy changes.
- [assoc](assoc.x) recalls letters A through D from damaged images.
  [hopfield](hopfield.x) assigns workers to tasks. Compare the selected
  matrix entries with the genetic approach in [gatask](gatask.x).

## Adaptation

- [gastring](gastring.x) evolves a target of 2 to 40 letters or spaces.
  Gold marks matches. The search pauses when it finds the target.
- [gabump](gabump.x) searches a single peak. Increase the variance from
  0.05 to 1 for the original broad peak. [gasurf](gasurf.x) searches
  nine peaks in two dimensions.
- [gatask](gatask.x) maximizes the sum of the selected entries in
  `hop1.dat`. Hopfield uses the same 6 by 6 matrix as costs.
- [gaipd](gaipd.x) evolves strategies with one or two rounds of memory.
  As in the C programs, mutual cooperation pays 4 here and 3 in EIPD.
- [zcs](zcs.x) learns to navigate Woods 1 and Woods 7.
  [zcscup](zcscup.x) adds one memory bit to collect two cups.
  **Step** makes one decision. Bars show the last 50 trial lengths.
  **Rules** pauses the simulation and lists classifiers by strength.
- [mlp](mlp.x) trains a multilayer perceptron. Choose XOR, logistic,
  Henon or compression. **Step** performs one training update.

## Porting choices

The [examples manifest](../manifest.txt) sets the IDE order. Each
`cbn/` entry has one editable file with its own model and data.
All 39 examples share [chrome.x](chrome.x). Keep that file beside
the app source when building outside this checkout. The browser SDK
supplies it automatically. No terminal setup,
external input files or plotting drivers are required. The ports offer
selected presets and parameter ranges. Other constants, rules and input
tables are available in the source. Randomized models use repeatable
streams. A particular C library's random sequence can differ.

Simulations return to the frame loop between bounded batches of work.
Some views preserve square cells or the original geometry, so their
plots can leave margins. Grid sizes, iteration limits and history lengths
are bounded for phones. Display resolution and simulation size are
separate, and rotating a view need not add cells or change a trajectory.
