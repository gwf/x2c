/* The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
 *
 * Adapted from the contributions recorded in ../../benchmarks.json.
 * SPDX-License-Identifier: BSD-3-Clause
 */

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
  int n = argc > 1 ? atoi(argv[1]) : 100;
  Array u = [], v = [], scratch = [];
  for (int i = 0; i < n; i++) {
    u.push(1.0);
    v.push(0.0);
    scratch.push(0.0);
  }
  for (int i = 0; i < 10; i++) {
    _ata_times(u, v, scratch);
    _ata_times(v, u, scratch);
  }
  double uv = 0.0, vv = 0.0;
  for (int i = 0; i < n; i++) {
    uv += u[i].double() * v[i].double();
    vv += v[i].double() * v[i].double();
  }
  printf("%.9f\n", sqrt(uv / vv));
  return 0;
}

static void _ata_times(Array input, Array output, Array scratch) {
  _multiply(input, scratch, 0);
  _multiply(scratch, output, 1);
}

static void _multiply(Array input, Array output, int transpose) {
  int n = input.len();
  if (n < 256) {
    _rows(input, output, 0, n, transpose);
    return;
  }
  Array jobs = auto [];
  for (int worker = 0; worker < 6; worker++)
    jobs.push(%!() => _rows(input, output,
      n * worker / 6, n * (worker + 1) / 6, transpose));
  Thread.run(jobs);
}

static void _rows(Array input, Array output, int first, int last, int transpose) {
  int n = input.len();
  for (int i = first; i < last; i++) {
    double sum = 0.0;
    for (int j = 0; j < n; j++)
      sum += (transpose ? _entry(j, i) : _entry(i, j)) *
        input[j].double();
    output[i] = sum;
  }
}

static double _entry(int i, int j) =>
  1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);
