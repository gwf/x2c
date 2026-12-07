# Current benchmark results

[Score history](history.md) | [Full results table](current.md) | [Structured data](current.json) | [Log-scale summary](charts/runtime-source-size.svg) | [Linear summary](charts/runtime-source-size-linear.svg) | [Per-problem profiles](charts/implementation-profiles.svg) | [Runtime and source-size distributions](charts/runtime-loc-distributions.svg)

![Runtime and source size](charts/runtime-source-size.png)

Chart labels use **x2c** for the idiomatic implementation and **x2c*** for
the tuned implementation. The default summary uses logarithmic axes.

All chart ratios use each problem's C runtime and Python source size as
baselines, matching the tables. Dashed lines mark 1x. Compressed source uses
Python gzip bytes. Source ratios are unavailable where Python is absent.
The summary uses geometric means; table medians and arithmetic means remain
explicitly labeled. Profiles and distributions retain logarithmic scales.

## Latest local measurement

Run **20261207T223227Z**, measured on **2026-12-07 UTC**, uses the local
Apple M4 Max profile. All twenty x2c programs passed their official fixtures.
The harness measured twelve fresh processes per program after one warmup.
The benchmark sources match revision
`3c0cd1e68e47a5c6544bb1a3d53c4a08b2d14332`. The receipt lists concurrent
edits to other examples in the same worktree.

Across the eight shared problems, tuned x2c takes **1.18x C elapsed time**
and **1.00x Rust elapsed time**, using geometric means of matched workload
ratios. The foreign measurements come from calibration `c19b66401dd2c0c9`.
Java includes fresh-JVM startup and JIT compilation.

An additional paired experiment used the same compiler to build the previous
and current benchmark programs. Each benchmark ran the local profile ten
times per executable in rotated order on the same machine. The C column gives
the fresh median wall time. Each ratio divides a tuned median by that C median.

| Workload | C (ms) | Previous tuned (ms) | Current tuned (ms) | Previous / C | Current / C |
| --- | ---: | ---: | ---: | ---: | ---: |
| knucleotide | 10.164 | 16.431 | 13.496 | 1.617 | 1.328 |
| binarytrees | 37.264 | 9.041 | 8.723 | 0.243 | 0.234 |
| revcomp | 2.291 | 2.923 | 2.898 | 1.276 | 1.265 |
| mandelbrot | 3.743 | 4.692 | 3.839 | 1.253 | 1.026 |
| fasta | 4.649 | 4.836 | 4.904 | 1.040 | 1.055 |
| fannkuchredux | 4.656 | 4.646 | 4.536 | 0.998 | 0.974 |
| spectralnorm | 5.692 | 6.651 | 4.600 | 1.168 | 0.808 |

The previous benchmark sources are from `f1b4452b7`. These timings include
process startup. Input generation and output comparison precede measurement.

## Files in this snapshot

This directory holds the promoted snapshot: the report, four chart views in
PNG/SVG/PDF, plotted measurements and summaries in CSV, and chart provenance.
[Score history](history.md) retains compact headline ratios from published
runs, with [structured history](history.json) for all language scores,
cohorts and calibration identities. The provenance records the measured revision, run ID, and report hash.

- [Summary PDF](charts/runtime-source-size.pdf)
- [Measurements CSV](charts/measurements.csv) and [summary CSV](charts/summaries.csv)
- [Chart provenance](charts/provenance.json), including the report SHA-256
- [Original run archive, profiles, raw samples and source audits](https://github.com/gwf/x2c/tree/a9aeff5b843878fd102b31402a522d2f0a1d2d6c/examples/shootout/results/runs/20261101T204543Z)


## Refresh the promoted snapshot

`make shoot-run` records scratch measurements under ignored
`examples/build/shootout/`. It leaves this published snapshot intact.
`make shoot-update` promotes the new report to `current.json` and `current.md`
in this directory and retains its summary scores in `history.json` and
`history.md`. Previous score rows remain when the current report is replaced.
Scratch build cleanup does not remove these files.

Render the promoted report without running benchmarks:

```sh
python3 examples/shootout/tools/render-charts.py \
  examples/shootout/results/current.json \
  examples/shootout/results/charts
```

The optional plotting dependencies are pinned in
[requirements-charts.txt](../tools/requirements-charts.txt). Keep the existing
single renderer; do not copy it into each saved result directory.

After an update, regenerate the figures and commit the report and charts
together. Check that `charts/provenance.json` names the same run ID and
report SHA-256. The [suite guide](../README.md) describes measurement,
calibration and reference coverage.
