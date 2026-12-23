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

Run **20261212T205042Z** used the local Apple M4 Max profile on
**2026-12-12 UTC**. All 75 admitted programs passed the official fixtures.
Calibration `5721ebf1bf01d133` measured each program in 56 fresh processes
after one warmup, rotating the order across languages. The measured
revision was `f376e0aa4f9d75f5298b787a6563593519b22c66`.

Across the eight shared problems, tuned x2c took **1.01x C elapsed time**
and **0.90x Rust elapsed time**. These geometric means apply to the small
local inputs. Process and worker startup can account for much of a short
run. The ratios can change substantially at larger input sizes. Java
timings include fresh-JVM startup and JIT compilation.

## Comparing two revisions of the tuned programs

We also compiled both sets of tuned programs with the same x2c compiler.
For each problem we checked the local input against the C output, then
timed ten fresh processes per program in rotating order. Each time below
is a median. The ratios use the C times from this separate experiment.

| Workload | C (ms) | Previous tuned (ms) | Current tuned (ms) | Previous / C | Current / C |
| --- | ---: | ---: | ---: | ---: | ---: |
| knucleotide | 10.412 | 14.958 | 13.665 | 1.437 | 1.312 |
| binarytrees | 35.000 | 9.482 | 8.779 | 0.271 | 0.251 |
| revcomp | 2.499 | 3.166 | 3.021 | 1.267 | 1.209 |
| mandelbrot | 3.858 | 4.758 | 3.989 | 1.233 | 1.034 |
| fasta | 4.804 | 5.096 | 5.111 | 1.061 | 1.064 |
| fannkuchredux | 4.511 | 5.147 | 4.706 | 1.141 | 1.043 |
| spectralnorm | 5.437 | 6.376 | 4.473 | 1.173 | 0.823 |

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
- [Archive of the earlier 2026-11-01 run, with its profiles, raw samples and
  source audits](https://github.com/gwf/x2c/tree/a9aeff5b843878fd102b31402a522d2f0a1d2d6c/examples/shootout/results/runs/20261101T204543Z)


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
