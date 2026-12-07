/* The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
 *
 * Adapted from the contributions recorded in ../../benchmarks.json.
 * SPDX-License-Identifier: BSD-3-Clause
 */

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include "typed-array.x"

int main(int argc, char **argv) {
  int n = argc > 1 ? atoi(argv[1]) : 100;
  ArrayDbl u = ArrayDbl.new(), v = ArrayDbl.new(), scratch = ArrayDbl.new();
  for (int i = 0; i < n; i++) {
    u.push(1.0);
    v.push(0.0);
    scratch.push(0.0);
  }
  _iterate(u, v, scratch, n);
  double uv = 0.0, vv = 0.0;
  for (int i = 0; i < n; i++) {
    uv += u[i] * v[i];
    vv += v[i] * v[i];
  }
  printf("%.9f\n", sqrt(uv / vv));
  return 0;
}

static void _iterate(ArrayDbl u, ArrayDbl v, ArrayDbl scratch, int n) {
  if (n < 500) {
    _products(u, v, scratch, 0, n, NULL, NULL);
    return;
  }
  Array jobs = auto [], starts = auto [];
  Channel done = auto Channel.new(6);
  for (int worker = 0; worker < 6; worker++) {
    Channel start = Channel.new(1);
    starts.push(start);
    jobs.push(%!() => _products(u, v, scratch, n * worker / 6,
      n * (worker + 1) / 6, done, start));
  }
  jobs.push(%!() => {
    for (int step = 1; step < 40; step++) {
      for (int worker = 0; worker < 6; worker++) done.receive();
      foreach (Channel start in starts) start.send(1);
    }
  });
  Thread.run(jobs);
  foreach (Channel start in starts) start.free();
}

static void _products(ArrayDbl u, ArrayDbl v, ArrayDbl scratch,
  int first, int last, Channel done, Channel start) {
  for (int step = 0; step < 40; step++) {
    switch (step % 4) {
      case 0: _rows(u, scratch, first, last, 0); break;
      case 1: _rows(scratch, v, first, last, 1); break;
      case 2: _rows(v, scratch, first, last, 0); break;
      case 3: _rows(scratch, u, first, last, 1); break;
    }
    if (done && step < 39) {
      done.send(1);
      start.receive();
    }
  }
}

static void _rows(ArrayDbl input, ArrayDbl output,
  int first, int last, int transpose) {
  int n = input.len();
  for (int i = first; i < last; i++) {
    double sum = 0.0;
    int denominator = transpose ? _entry(0, i) : _entry(i, 0);
    for (int j = 0; j < n; j++) {
      sum += (1.0 / denominator) * input[j];
      // Adjacent denominators differ by i + j + 1 (A), or i + j + 2 (At).
      denominator += i + j + 1 + transpose;
    }
    output[i] = sum;
  }
}

static int _entry(int i, int j) =>
  (i + j) * (i + j + 1) / 2 + i + 1;
