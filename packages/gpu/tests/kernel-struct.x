#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

import "gpu" with Gpu, GpuBuffer, Compute, Frame;

enum { COUNT = 128 };

typedef struct Params {
  float scale, bias, limit;
  uint32_t count;
} Params;

static Gpu device;
static GpuBuffer values;
static Compute kernel;
typedef struct Item { float x, y, z, w; } Item;

static Item input[COUNT];
static Params params = { 1.3f, -0.125f, 0.25f, COUNT };
static int started, completed, planted;

$gpu.kernel()
static void generated(unsigned i, Params p, Item *values) {
  values[i].x = values[i].x * p.scale + p.bias;
  values[i].y = values[i].y - p.bias;
}

static void checked(const void *data, size_t bytes) {
  if (!data || bytes != sizeof input) {
    puts("STRUCT FAIL: readback");
    completed = 1;
    return;
  }
  float actual[COUNT * 4];
  memcpy(actual, data, bytes);
  int mismatches = 0;
  float largest_error = 0;
  Item expected_values[COUNT];
  memcpy(expected_values, input, sizeof input);
  for (int i = 0; i < COUNT; i++) generated(i, params, expected_values);
  float expected_values_as_float[COUNT * 4];
  memcpy(expected_values_as_float, expected_values, sizeof expected_values);
  for (int i = 0; i < COUNT * 4; i++) {
    float expected = expected_values_as_float[i];
    if (planted && i == 28) expected += 0.01f;
    float error = fabsf(actual[i] - expected);
    if (error > largest_error) largest_error = error;
    if (!(error <= 0.0000005f)) mismatches++;
  }
  printf("STRUCT %s: %d values, %d mismatches, max error %.9g, tolerance 5e-7\n",
         mismatches ? "FAIL" : "PASS", COUNT * 4, mismatches, largest_error);
  fflush(stdout);
  completed = 1;
}

static void setup(Gpu gpu) {
  device = gpu;
  kernel = generated_compute(gpu);
  values = gpu.buffer(sizeof input);
  float seeds[COUNT * 4];
  for (int i = 0; i < COUNT * 4; i++)
    seeds[i] = ((i * 37) % 97 - 48) / 31.0f;
  memcpy(input, seeds, sizeof input);
  gpu.write(values, 0, input, sizeof input);
}

static void frame(Gpu gpu, Frame frame) {
  if (completed) {
    gpu.close();
    return;
  }
  if (started) return;
  started = 1;
  generated_dispatch(gpu, kernel, values, params);
  gpu.read(values, checked);
}

int main(int argc, char **argv) {
  planted = argc == 2 && strcmp(argv[1], "--plant") == 0;
  return Gpu.run("GPU struct kernel", setup, frame);
}
