/* The Computer Language Benchmarks Game
 * https://salsa.debian.org/benchmarksgame-team/benchmarksgame/
 *
 * Adapted from the contributions recorded in ../../benchmarks.json.
 * SPDX-License-Identifier: BSD-3-Clause
 */

#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
  int size = atoi(argv[1]);
  Buffer header = auto Buffer.new();
  header.printf("P4\n%d %d\n", size, size);
  Stdout.write_buffer(header);
  if (size <= 0) return 0;
  size_t stride = ((size_t) size + 7) / 8, length = size * stride;
  unsigned char *pixels = xmalloc(length);
  defer xfree(pixels);
  if (size < 256) {
    for (int y = 0; y < size; y++) _row(pixels + y * stride, y, size);
  }
  else {
    Array jobs = auto [];
    int next = 0;
    Mutex cursor = auto Mutex.new();
    for (int i = 0; i < 6; i++) jobs.push(%!() using &next => {
      for (;;) {
        int first;
        $lock(cursor) {
          first = next;
          next += 8;
        }
        if (first >= size) break;
        for (int y = first; y < size && y < first + 8; y++)
          _row(pixels + y * stride, y, size);
      }
    });
    Thread.run(jobs);
  }
  Stdout.write_all(pixels, length);
  return 0;
}

static void _row(unsigned char *bytes, int y, int size) {
  for (int x = 0; x < size; x += 8) {
    int bits = size - x < 8 ? size - x : 8;
    unsigned byte = 0;
    for (int b = 0; b < bits; b++)
      byte = (byte << 1) | _inside(x + b, y, size);
    *bytes++ = byte << (8 - bits);
  }
}

static unsigned _inside(int x, int y, int size) {
  double zr = 0.0, zi = 0.0, tr = 0.0, ti = 0.0;
  double cr = 2.0 * x / size - 1.5, ci = 2.0 * y / size - 1.0;
  for (int i = 0; i < 50 && tr + ti <= 4.0; i++) {
    zi = 2.0 * zr * zi + ci;
    zr = tr - ti + cr;
    tr = zr * zr;
    ti = zi * zi;
  }
  return tr + ti <= 4.0;
}
