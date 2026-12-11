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
static float input[COUNT];
static Params params = { 1.3f, -0.125f, 0.25f, COUNT };
static int started, completed, planted;

$gpu.kernel()
static void generated(unsigned i, Params p, float *values) {
  float value = values[i];
  if (value < p.limit) {
    value = value * p.scale;
  } else {
    value = value - p.bias;
  }
  for (unsigned j = 0; j < 3; j++) value += p.bias;
  values[i] = value;
}

static void checked(const void *data, size_t bytes) {
  if (!data || bytes != sizeof input) {
    puts("FLOW FAIL: readback");
    completed = 1;
    return;
  }
  const float *actual = data;
  int mismatches = 0;
  float largest_error = 0;
  float expected_values[COUNT];
  memcpy(expected_values, input, sizeof input);
  for (int i = 0; i < COUNT; i++) generated(i, params, expected_values);
  for (int i = 0; i < COUNT; i++) {
    float expected = expected_values[i];
    if (planted && i == 7) expected += 0.01f;
    float error = fabsf(actual[i] - expected);
    if (error > largest_error) largest_error = error;
    if (!(error <= 0.0000005f)) mismatches++;
  }
  printf("FLOW %s: %d values, %d mismatches, max error %.9g, tolerance 5e-7\n",
         mismatches ? "FAIL" : "PASS", COUNT, mismatches, largest_error);
  fflush(stdout);
  completed = 1;
}

static void setup(Gpu gpu) {
  device = gpu;
  kernel = generated_compute(gpu);
  values = gpu.buffer(sizeof input);
  for (int i = 0; i < COUNT; i++) input[i] = ((i * 37) % 97 - 48) / 31.0f;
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
  return Gpu.run("GPU scalar flow", setup, frame);
}
