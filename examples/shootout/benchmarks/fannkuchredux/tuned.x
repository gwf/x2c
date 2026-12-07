/* The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
 *
 * Adapted from the contributions recorded in ../../benchmarks.json.
 * SPDX-License-Identifier: BSD-3-Clause
 */

#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
  int n = argc > 1 ? atoi(argv[1]) : 7;
  printf("Pfannkuchen(%d) = %d\n", n, _fannkuch(n));
  return 0;
}

static int _fannkuch(int n) {
  long total = 1;
  for (int i = 2; i <= n; i++) total *= i;
  int workers = n < 9 ? 1 : 6, maximum = 0, checksum = 0;
  Array jobs = auto [];
  int maxima[6] = {}, checksums[6] = {};
  for (int worker = 0; worker < workers; worker++) {
    long first = total * worker / workers, last = total * (worker + 1) / workers;
    int *high = &maxima[worker], *sum = &checksums[worker];
    if (workers == 1) _run_chunk(n, first, last, high, sum);
    else jobs.push(%!() => _run_chunk(n, first, last, high, sum));
  }
  if (jobs.len()) Thread.run(jobs);
  for (int i = 0; i < workers; i++) {
    if (maxima[i] > maximum) maximum = maxima[i];
    checksum += checksums[i];
  }
  printf("%d\n", checksum);
  return maximum;
}

static void _run_chunk(int n, long first, long last, int *high, int *sum) {
  int permutation[n], working[n], counts[n];
  for (int i = 0; i < n; i++) {
    permutation[i] = i;
    counts[i] = i + 1;
  }
  if (first) _seek(permutation, counts, n, first);
  int maximum = 0, checksum = 0;
  for (long index = first; index < last; index++) {
    if (!permutation[0]) {
      _advance(permutation, counts, n);
      continue;
    }
    for (int i = 0; i < n; i++) working[i] = permutation[i];
    int flips = 0;
    for (int k = working[0]; k; k = working[0]) {
      for (int i = 0, j = k; i < j; i++, j--) {
        int value = working[i];
        working[i] = working[j];
        working[j] = value;
      }
      flips++;
    }
    if (flips > maximum) maximum = flips;
    checksum += index % 2 ? -flips : flips;
    _advance(permutation, counts, n);
  }
  *high = maximum;
  *sum = checksum;
}

static void _seek(int *permutation, int *counts, int n, long index) {
  long factor = 1;
  for (int i = 2; i < n; i++) factor *= i;
  for (int r = n - 1; r > 0; r--) {
    int rotations = index / factor;
    index %= factor;
    counts[r] = r + 1 - rotations;
    for (int i = 0; i < rotations; i++) _rotate(permutation, r);
    factor /= r;
  }
}

static void _rotate(int *permutation, int last) {
  int first = permutation[0];
  for (int i = 0; i < last; i++) permutation[i] = permutation[i + 1];
  permutation[last] = first;
}

static int _advance(int *permutation, int *counts, int n) {
  for (int r = 1; r < n; r++) {
    _rotate(permutation, r);
    int remaining = counts[r] - 1;
    counts[r] = remaining;
    if (remaining) return 1;
    counts[r] = r + 1;
  }
  return 0;
}
