# x2c Benchmarks Game result

- Run: `20261212T205042Z`
- Baseline: `5721ebf1bf01d133`
- Profile: `local`
- Samples: 56 fresh-process x2c measurements after 1 warmup(s)
- `idiomatic` is `main.x`, using ordinary x2c collections and APIs.
  `tuned` is `tuned.x`, using typed containers and other
  x2c optimizations within the same official specification.
- C, Python, Rust, C++, Go, and Java are unchanged contributed programs.
  These are local measurements, not the official site's timings.
- Java starts a fresh JVM per sample, including startup and JIT compilation.
  The separate process warmup does not warm the measured JVM.
- Time uses C as the implicit 1.00 baseline; SLOC uses Python as the
  implicit 1.00 baseline. Larger values mean more cost.
- N/A means there is no admitted contribution for that problem.
- Summary rows use only the 8 problems shared by every column:
  nbody, spectralnorm, fannkuchredux, mandelbrot, fasta, revcomp, regexredux, pidigits

## Elapsed time / C

| Benchmark | C | idiomatic x2c | tuned x2c | Python | Rust | C++ | Go | Java |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| nbody | 1.00 | 1.87 | 0.92 | 69.35 | 1.24 | 0.84 | 0.93 | 2.10 |
| spectralnorm | 1.00 | 3.11 | 0.83 | 44.92 | 1.13 | 1.30 | 0.82 | 8.97 |
| fannkuchredux | 1.00 | 2.49 | 1.05 | 18.54 | 0.79 | 0.78 | 2.21 | 10.18 |
| mandelbrot | 1.00 | 1.03 | 1.03 | 24.43 | 0.80 | 1.04 | 1.36 | 10.15 |
| fasta | 1.00 | 4.12 | 1.06 | 18.17 | 2.44 | 1.03 | 1.80 | 9.48 |
| knucleotide | 1.00 | 8.44 | 1.31 | 8.23 | N/A | N/A | N/A | N/A |
| revcomp | 1.00 | 2.87 | 1.22 | 7.27 | 1.25 | 23.15 | 1.33 | 13.61 |
| binarytrees | 1.00 | 0.86 | 0.27 | N/A | 0.13 | 0.18 | 0.55 | 1.17 |
| regexredux | 1.00 | 1.89 | 1.03 | 5.90 | 0.93 | 2.01 | 12.60 | 8.87 |
| pidigits | 1.00 | 1.04 | 1.00 | 1.43 | 1.01 | 1.05 | 2.59 | 10.93 |
| **Median** | **1.00** | **2.19** | **1.03** | **18.35** | **1.07** | **1.05** | **1.58** | **9.81** |
| **Arithmetic mean** | **1.00** | **2.30** | **1.01** | **23.75** | **1.20** | **3.90** | **2.96** | **9.29** |

## Source lines / Python

| Benchmark | C | idiomatic x2c | tuned x2c | Python | Rust | C++ | Go | Java |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| nbody | 1.38 | 1.15 | 0.92 | 1.00 | 2.26 | 1.62 | 1.37 | 1.54 |
| spectralnorm | 1.50 | 1.42 | 2.03 | 1.00 | 2.53 | 0.97 | 2.08 | 1.17 |
| fannkuchredux | 1.01 | 1.14 | 0.98 | 1.00 | 1.12 | 1.42 | 1.47 | 0.60 |
| mandelbrot | 2.09 | 1.67 | 1.52 | 1.00 | 4.42 | 2.24 | 2.00 | 1.42 |
| fasta | 2.11 | 1.18 | 1.23 | 1.00 | 0.81 | 1.76 | 2.61 | 2.02 |
| knucleotide | 0.87 | 0.35 | 0.52 | 1.00 | N/A | N/A | N/A | N/A |
| revcomp | 2.32 | 1.12 | 2.47 | 1.00 | 3.68 | 1.41 | 1.74 | 4.32 |
| binarytrees | N/A | N/A | N/A | N/A | N/A | N/A | N/A | N/A |
| regexredux | 1.02 | 0.50 | 0.81 | 1.00 | 0.46 | 2.54 | 0.62 | 0.43 |
| pidigits | 0.87 | 1.17 | 1.13 | 1.00 | 2.87 | 0.96 | 1.65 | 1.87 |
| **Median** | **1.44** | **1.16** | **1.18** | **1.00** | **2.39** | **1.52** | **1.69** | **1.48** |
| **Arithmetic mean** | **1.54** | **1.17** | **1.38** | **1.00** | **2.27** | **1.62** | **1.69** | **1.67** |


The median and the mean are orientation aids, not composite scores.
Read individual workloads; these summaries are not a language ranking.
